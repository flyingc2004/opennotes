import AppKit

/// A dismissible message with one undo action.
///
/// Kept separate from the window so the wording, expiry, and replacement
/// rules can be tested without a screen.
struct Toast {
    let message: String
    let undoTitle: String
    let expiry: Date
    let undo: () -> Void
    /// False for a message with nothing to take back, whose "好" is only a way
    /// to dismiss it. ⌘Z is not its to take.
    let takesUndoShortcut: Bool

    /// How long a toast stays up. Long enough to notice and react to, short
    /// enough not to become furniture.
    static let lifetime: TimeInterval = 6

    init(message: String, undoTitle: String = "撤销", now: Date = Date(), undo: @escaping () -> Void) {
        self.message = message
        self.undoTitle = undoTitle
        self.expiry = now.addingTimeInterval(Toast.lifetime)
        self.undo = undo
        self.takesUndoShortcut = true
    }

    /// A message to read, dismissed with "好".
    init(notice message: String, now: Date) {
        self.message = message
        self.undoTitle = "好"
        self.expiry = now.addingTimeInterval(Toast.lifetime)
        self.undo = {}
        self.takesUndoShortcut = false
    }

    func hasExpired(at now: Date) -> Bool { now >= expiry }

    /// Phrasing for "you just archived something". Named notes read better
    /// than a count, but an untitled note has no name to use.
    static func archivedMessage(noteName: String) -> String {
        let trimmed = noteName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "便签已归档" : "已归档“\(shorten(trimmed))”"
    }

    static func labelRemovedMessage(label: String) -> String { "已移除 #\(label)" }

    static func hiddenMessage(count: Int, label: String?) -> String {
        let noun = count == 1 ? "张便签" : "张便签"
        if let label = label {
            return "已隐藏 \(count) \(noun)（#\(label)）"
        }
        return "已隐藏 \(count) \(noun)"
    }

    /// One calm sentence for what a storage switch carried over, or nil when
    /// there was nothing to carry. What went wrong is said last and plainly.
    static func storageMovedMessage(_ report: StorageSwitchReport) -> String? {
        func count(_ n: Int, _ singular: String, _ plural: String) -> String {
            "\(n) \(n == 1 ? singular : plural)"
        }
        var moved: [String] = []
        if report.notes > 0 { moved.append(count(report.notes, "张便签", "张便签")) }
        if report.archived > 0 { moved.append("\(report.archived) 张归档便签") }
        if report.trashed > 0 { moved.append("\(report.trashed) 张已删除便签") }
        if report.attachments > 0 { moved.append(count(report.attachments, "个附件", "个附件")) }

        var message = ""
        if !moved.isEmpty {
            message = "已移动 " + moved.dropLast().joined(separator: ", ")
                + (moved.count > 1 ? " 和 " : "") + (moved.last ?? "")
            if report.merged > 0 { message += "，已合并 \(report.merged) 项" }
        }
        var problems: [String] = []
        if report.couldNotCopy > 0 { problems.append("有 \(report.couldNotCopy) 项未能拷贝") }
        if report.notReadable > 0 { problems.append("有 \(report.notReadable) 项尚未下载") }
        if !problems.isEmpty {
            message += (message.isEmpty ? "" : "; ") + problems.joined(separator: ", ")
        }
        return message.isEmpty ? nil : message
    }

    /// Keep a long first line from pushing the undo button off the toast.
    static func shorten(_ text: String, limit: Int = 34) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)) + "…"
    }
}

/// Single floating toast, bottom-center of the screen under the pointer.
///
/// Only one is ever on screen: a second action replaces the first, because a
/// stack of undo offers is noise and only the most recent one is the thing
/// the user is reacting to.
@MainActor
final class ToastController {
    private var panel: NSPanel?
    private var current: Toast?
    private var dismissWorkItem: DispatchWorkItem?

    private let messageLabel = NSTextField(labelWithString: "")
    private let undoButton = NSButton(title: "撤销", target: nil, action: nil)

    /// The toast currently showing, if any. Exposed so its undo can be fired
    /// from a keyboard shortcut as well as the button.
    var visibleToast: Toast? { current }

    func show(_ toast: Toast) {
        current = toast
        messageLabel.stringValue = toast.message
        undoButton.title = toast.undoTitle

        let panel = panel ?? makePanel()
        self.panel = panel
        panel.contentView?.layoutSubtreeIfNeeded()
        sizeAndPosition(panel)
        panel.orderFront(nil)

        dismissWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Toast.lifetime, execute: work)
    }

    /// Run the pending undo, if there is one. Returns false when there was
    /// nothing to undo, so a caller can pass the keystroke along.
    @discardableResult
    func performUndo() -> Bool {
        guard let toast = current else { return false }
        dismiss()
        toast.undo()
        return true
    }

    func dismiss() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        current = nil
        panel?.orderOut(nil)
    }

    // MARK: - Window

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 44),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        // Never steal focus — a toast interrupting typing would be worse than
        // the silence it replaces.
        panel.becomesKeyOnlyIfNeeded = true

        let background = NSVisualEffectView()
        background.translatesAutoresizingMaskIntoConstraints = false
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true

        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.font = NSFont.systemFont(ofSize: 12)
        messageLabel.lineBreakMode = .byTruncatingTail
        messageLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        undoButton.translatesAutoresizingMaskIntoConstraints = false
        undoButton.bezelStyle = .rounded
        undoButton.controlSize = .small
        undoButton.target = self
        undoButton.action = #selector(undoTapped)
        undoButton.setContentHuggingPriority(.required, for: .horizontal)
        undoButton.setAccessibilityLabel("撤销上一步操作")

        background.addSubview(messageLabel)
        background.addSubview(undoButton)
        panel.contentView = background

        NSLayoutConstraint.activate([
            messageLabel.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 14),
            messageLabel.centerYAnchor.constraint(equalTo: background.centerYAnchor),
            undoButton.leadingAnchor.constraint(equalTo: messageLabel.trailingAnchor, constant: 12),
            undoButton.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -12),
            undoButton.centerYAnchor.constraint(equalTo: background.centerYAnchor)
        ])
        return panel
    }

    @objc private func undoTapped() {
        performUndo()
    }

    private func sizeAndPosition(_ panel: NSPanel) {
        let fitting = panel.contentView?.fittingSize ?? NSSize(width: 320, height: 44)
        let size = NSSize(width: max(260, min(fitting.width, 460)), height: max(40, fitting.height))

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            panel.setContentSize(size)
            panel.center()
            return
        }
        panel.setFrame(
            NSRect(
                x: visible.midX - size.width / 2,
                y: visible.minY + 28,
                width: size.width,
                height: size.height
            ),
            display: true
        )
    }
}
