import AppKit
import KeyboardShortcuts

/// The app's menus: the status-bar menu, the hidden main menu that gives text
/// views their standard shortcuts, and the storage warning in the menu bar
/// icon. Every item names its target, so none depends on the responder chain
/// finding the app delegate.
@MainActor final class MenuBarController: NSObject, NSMenuDelegate {
    private let store: NoteStore
    private let settings: Settings
    private let desk: DeskController
    private let capture: CaptureCoordinator
    private let storage: StorageCoordinator
    private let undo: UndoCenter
    private let updates: UpdateService
    /// Holds the Note menu's actions: its items do not retain their target.
    private let noteMenu: NoteMenu

    // `deinit` is not main-actor isolated, and it is the only code that reads
    // this off the actor.
    nonisolated(unsafe) private var statusItem: NSStatusItem!
    private var hideAllItem: NSMenuItem!
    private var dailyNoteItem: NSMenuItem!
    private var storageWarningItem: NSMenuItem!
    private var showLabelsItem: NSMenuItem!
    private(set) var statusSourceItem: NSMenuItem!
    private var overFullScreenItem: NSMenuItem!
    private var hideWhileSharingItem: NSMenuItem!

    init(
        store: NoteStore,
        settings: Settings,
        desk: DeskController,
        capture: CaptureCoordinator,
        storage: StorageCoordinator,
        undo: UndoCenter,
        updates: UpdateService
    ) {
        self.store = store
        self.settings = settings
        self.desk = desk
        self.capture = capture
        self.storage = storage
        self.undo = undo
        self.updates = updates
        self.noteMenu = NoteMenu(
            keyNote: { [weak desk] in desk?.focusedController() },
            keyDaily: { [weak desk] in desk?.focusedDailyNote() },
            canCycle: { [weak desk] in desk?.canCycleNotes ?? false },
            cycle: { [weak desk] step in desk?.cycleNotes(by: step) },
            showActions: { [weak desk] in desk?.toggleActionPalette() }
        )
        super.init()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let statusItem = statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
    }

    /// The icon's place on screen, for a note that fades toward it.
    var iconFrame: NSRect? { statusItem?.button?.window?.frame }

    /// The status-bar menu, once `install()` has built it.
    var statusMenu: NSMenu? { statusItem?.menu }

    func install() {
        installMainMenu()
        setupMenuBar()
        desk.paletteMenus = { [weak self] in
            guard let self = self else { return [] }
            self.refreshStatusItems()
            return self.paletteMenuList
        }
    }

    /// The menus the ⌘K palette lists: the Note and View menus, and the menu bar menu.
    private var paletteMenuList: [NSMenu] = []

    /// Follow the store's health so a failing write shows in the menu bar icon.
    func startObservingStorageHealth() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refreshStorageHealth),
            name: NoteStore.healthDidChange,
            object: nil
        )
    }

    /// Even though we're an accessory (no Dock icon, no system menu bar),
    /// installing a main menu lets standard key equivalents like ⌘C / ⌘V /
    /// ⌘X / ⌘A / ⌘Z reach the focused text view via `performKeyEquivalent`.
    /// It also gives us a home for ⌘, → Settings and for the Note menu's
    /// keyboard shortcuts.
    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        add("设置…", #selector(StorageCoordinator.openSettings), target: storage, key: ",", to: appMenu)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出便签中文版",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        add("撤销", #selector(UndoCenter.undoLastAction(_:)), target: undo, key: "z", to: editMenu)
        let redoItem = editMenu.addItem(withTitle: "重做", action: NSSelectorFromString("redo:"), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: NSSelectorFromString("cut:"), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: NSSelectorFromString("copy:"), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: NSSelectorFromString("paste:"), keyEquivalent: "v")
        let pastePlainItem = editMenu.addItem(
            withTitle: "粘贴并匹配样式",
            action: NSSelectorFromString("pasteAsPlainText:"),
            keyEquivalent: "V"
        )
        pastePlainItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "全选", action: NSSelectorFromString("selectAll:"), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let noteMenuItem = NSMenuItem()
        let noteSubmenu = noteMenu.makeMenu()
        noteMenuItem.submenu = noteSubmenu
        mainMenu.addItem(noteMenuItem)
        paletteMenuList = [noteSubmenu]

        // Text size follows the platform convention rather than hiding in
        // Settings — it is the shortcut people already know.
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "显示")
        add("放大文字", #selector(DeskController.increaseTextSize), target: desk, key: "+", to: viewMenu)
        add("缩小文字", #selector(DeskController.decreaseTextSize), target: desk, key: "-", to: viewMenu)
        add("实际大小", #selector(DeskController.resetTextSize), target: desk, key: "0", to: viewMenu)
        viewMenu.addItem(.separator())
        let sourceItem = add("显示 Markdown 源码", #selector(DeskController.toggleMarkdownSource), target: desk, key: "u", to: viewMenu)
        sourceItem.keyEquivalentModifierMask = [.command, .option]
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)
        paletteMenuList.append(viewMenu)

        NSApp.mainMenu = mainMenu
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, target: AnyObject, key: String = "", to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = target
        return item
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            applyNormalMenuBarIcon(to: button)
        }

        let menu = NSMenu()
        menu.delegate = self

        let versionItem = NSMenuItem(
            title: "便签中文版 · 日历与提醒  \(AppVersion.displayString(info: Bundle.main.infoDictionary ?? [:]))",
            action: nil,
            keyEquivalent: ""
        )
        versionItem.isEnabled = false
        menu.addItem(versionItem)

        // Hidden unless a write has actually failed; see refreshStorageHealth.
        storageWarningItem = NSMenuItem(title: "",
                                        action: #selector(showStorageFailure),
                                        keyEquivalent: "")
        storageWarningItem.target = self
        storageWarningItem.isHidden = true
        menu.addItem(storageWarningItem)

        menu.addItem(.separator())

        // Capture first — the things you actually do. Everything that
        // manages notes rather than making them goes in one submenu, which
        // keeps the top level at a glanceable seven rows.
        // Titles carry no chord text: the shortcuts are user-rebindable, and
        // `setShortcut(for:)` renders whatever is currently bound and keeps
        // it up to date. Spelling them out left the menu advertising chords
        // that no longer worked.
        showChord(.newNote,
                  on: add("新建便签", #selector(DeskController.newNote), target: desk, to: menu))
        showChord(.newFromClipboard,
                  on: add("从剪贴板新建", #selector(CaptureCoordinator.newNoteFromClipboard), target: capture, to: menu))
        showChord(.quickSwitcher,
                  on: add("查找便签…", #selector(DeskController.toggleQuickSwitcher), target: desk, to: menu))

        dailyNoteItem = add("今日日记", #selector(DeskController.toggleDailyNote), target: desk, to: menu)

        menu.addItem(.separator())

        let notesItem = NSMenuItem(title: "便签", action: nil, keyEquivalent: "")
        let notesMenu = NSMenu(title: "便签")
        showChord(.notesPanel,
                  on: add("所有便签…", #selector(DeskController.showNotesPanel), target: desk, to: notesMenu))

        hideAllItem = add("隐藏所有便签", #selector(DeskController.toggleHideAll), target: desk, to: notesMenu)
        showChord(.hideAll, on: hideAllItem)

        showLabelsItem = NSMenuItem(title: "显示标签", action: nil, keyEquivalent: "")
        showLabelsItem.identifier = ActionPalette.excludedIdentifier
        notesMenu.addItem(showLabelsItem)

        notesMenu.addItem(.separator())
        add("全部置顶", #selector(DeskController.floatAll), target: desk, to: notesMenu)
        add("全部贴到桌面", #selector(DeskController.deskAll), target: desk, to: notesMenu)
        overFullScreenItem = add(
            "在全屏应用上方显示", #selector(DeskController.toggleShowOverFullScreen), target: desk, to: notesMenu
        )
        hideWhileSharingItem = add(
            "共享屏幕时隐藏便签", #selector(DeskController.toggleHideWhileScreenSharing),
            target: desk, to: notesMenu
        )
        notesMenu.addItem(.separator())

        let arrangeItem = NSMenuItem(title: "排列便签", action: nil, keyEquivalent: "")
        let arrangeMenu = NSMenu()
        add("网格排列", #selector(DeskController.arrangeGrid), target: desk, to: arrangeMenu)
        add("层叠排列", #selector(DeskController.arrangeCascade), target: desk, to: arrangeMenu)
        arrangeItem.submenu = arrangeMenu
        notesMenu.addItem(arrangeItem)

        notesItem.submenu = notesMenu
        menu.addItem(notesItem)

        menu.addItem(.separator())
        if updates.isAvailable {
            add("每天自动检查更新", #selector(UpdateService.toggleAutomatic(_:)), target: updates, to: menu)
            add("检查更新…", #selector(UpdateService.checkForUpdates(_:)), target: updates, to: menu)
        }
        add("重新同步已勾选项…", #selector(retryChecked), target: self, to: menu)
        add("日历设置…", #selector(ReminderSync.calendarInfo), target: ReminderSync.shared, to: menu)
        add("提醒事项设置…", #selector(ReminderSync.info), target: ReminderSync.shared, to: menu)
        statusSourceItem = add("显示 Markdown 源码", #selector(DeskController.toggleMarkdownSource), target: desk, to: menu)
        add("设置…", #selector(StorageCoordinator.openSettings), target: storage, key: ",", to: menu)
        add("在访达中显示存储文件夹", #selector(StorageCoordinator.revealStorage), target: storage, to: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        statusItem.menu = menu
        paletteMenuList.append(menu)
    }

    /// Menu construction runs on the main thread; the library's helper is
    /// main-actor isolated and can't see that from here.
    private func showChord(_ name: KeyboardShortcuts.Name, on item: NSMenuItem) {
        MainActor.assumeIsolated { item.setShortcut(for: name) }
    }

    // MARK: - NSMenuDelegate

    /// Every menu item that shows a chord is also a global hotkey. While a
    /// menu is open AppKit puts the thread in tracking mode, which buffers the
    /// global hotkey and fires it once the menu closes — so the action would
    /// run twice. Suspend them for as long as the menu is up.
    private static let menuShortcuts: [KeyboardShortcuts.Name] =
        [.newNote, .newFromClipboard, .quickSwitcher, .notesPanel, .hideAll]

    func menuDidClose(_ menu: NSMenu) {
        KeyboardShortcuts.enable(MenuBarController.menuShortcuts)
    }

    func menuWillOpen(_ menu: NSMenu) {
        KeyboardShortcuts.disable(MenuBarController.menuShortcuts)
        refreshStatusItems()
    }

    /// Bring the menu bar menu's titles and states up to date.
    private func refreshStatusItems() {
        hideAllItem.title = desk.notesHidden ? "显示所有便签" : "隐藏所有便签"
        hideAllItem.isEnabled = desk.hasWindows
        statusSourceItem.state = desk.showsMarkdownSource ? .on : .off

        overFullScreenItem.state = settings.showOverFullScreenApps ? .on : .off
        hideWhileSharingItem.state = settings.hideWhileScreenSharing ? .on : .off

        // Rebuilt on open so newly added labels appear without a relaunch.
        showLabelsItem.submenu = makeLabelVisibilityMenu()
        let hiddenCount = settings.hiddenLabels.count
        showLabelsItem.title = hiddenCount == 0 ? "显示标签" : "显示标签（已隐藏 \(hiddenCount) 个）"

        let canShowDaily = desk.canShowDailyNote
        dailyNoteItem.isHidden = !canShowDaily
        if canShowDaily {
            dailyNoteItem.title = desk.isDailyNoteVisible ? "隐藏今日日记" : "显示今日日记"
        }
    }

    // MARK: - Labels

    private func makeLabelVisibilityMenu() -> NSMenu {
        let menu = NSMenu(title: "显示标签")
        let labels = store.allLabels()
        guard !labels.isEmpty else {
            let empty = NSMenuItem(title: "还没有标签", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return menu
        }

        let hidden = settings.hiddenLabels
        for label in labels {
            let item = NSMenuItem(title: "#\(label)",
                                  action: #selector(toggleLabelVisibility(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = label
            item.state = hidden.contains(label) ? .off : .on
            menu.addItem(item)
        }

        if !hidden.isEmpty {
            menu.addItem(.separator())
            let showAll = NSMenuItem(title: "显示所有标签",
                                     action: #selector(showAllLabels),
                                     keyEquivalent: "")
            showAll.target = self
            menu.addItem(showAll)
        }
        return menu
    }

    @objc private func toggleLabelVisibility(_ sender: NSMenuItem) {
        guard let label = sender.representedObject as? String else { return }
        desk.toggleLabelVisibility(label)
    }

    @objc private func showAllLabels() {
        desk.showAllLabels()
    }

    // MARK: - Storage health

    /// Swap the menu-bar icon for a warning and expose the failing file while
    /// notes aren't reaching disk. A silently failed save looks identical to a
    /// successful one, so this is the only signal the user gets.
    @objc private func refreshStorageHealth() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let button = self.statusItem?.button else { return }
            if let failure = self.store.lastFailure {
                button.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill",
                                       accessibilityDescription: "便签中文版无法保存")
                button.image?.isTemplate = true
                button.toolTip = failure.menuToolTip
                self.storageWarningItem.title = "⚠︎ " + failure.menuTitle
                self.storageWarningItem.isHidden = false
            } else {
                self.applyNormalMenuBarIcon(to: button)
                button.toolTip = "便签中文版 · 日历与提醒"
                self.storageWarningItem.isHidden = true
            }
        }
    }

    private func applyNormalMenuBarIcon(to button: NSStatusBarButton) {
        let name = "便签中文版 · 日历与提醒"
        button.image = NSImage(systemSymbolName: "calendar.badge.clock", accessibilityDescription: name)
            ?? NSImage(systemSymbolName: "calendar", accessibilityDescription: name)
        button.image?.isTemplate = true
        button.toolTip = name
    }

    @objc private func retryChecked() {
        ReminderSync.shared.retryChecked(desk.windowControllers)
    }

    @objc private func showStorageFailure() {
        guard let failure = store.lastFailure else { return }
        let alert = NSAlert()
        switch failure.kind {
        case .write:
            alert.messageText = "无法保存 \(failure.fileName)"
            alert.informativeText = """
            \(failure.error.localizedDescription)

            便签仍在窗口中，暂时无法写入磁盘。编辑时会继续尝试保存。请检查存储文件夹是否存在以及磁盘是否有足够空间。

            位置：\(failure.url.deletingLastPathComponent().path)
            """
        case .migration:
            alert.messageText = "无法转换 \(failure.fileName)"
            alert.informativeText = """
            \(failure.error.localizedDescription)

            便签现以 Markdown 格式保存。此旧版便签文件仍保留原样，修复前不会显示。应用会在每次启动时重试。

            位置：\(failure.url.deletingLastPathComponent().path)
            """
        case .olderVersion:
            alert.messageText = "有旧版便签待处理"
            alert.informativeText = """
            共享此文件夹的另一台 Mac 仍在使用旧版本。请先更新那台 Mac 上的便签应用，再重启本应用。

            位置：\(failure.url.deletingLastPathComponent().path)
            """
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: "在访达中显示存储文件夹")
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            storage.revealStorage()
        }
    }
}

extension StorageFailure {
    /// The warning line in the menu bar menu, without the leading symbol.
    var menuTitle: String {
        switch kind {
        case .write: return "无法保存 \(fileName)"
        case .migration: return "无法转换 \(fileName)"
        case .olderVersion: return "有旧版便签待处理"
        }
    }

    var menuToolTip: String {
        switch kind {
        case .write: return "无法将便签保存到 \(fileName)"
        case .migration: return "无法转换 \(fileName)"
        case .olderVersion:
            return "有旧版便签待处理，请更新其他 Mac 上的应用后重新启动"
        }
    }
}
