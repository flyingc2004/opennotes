import AppKit

/// The pin in a note's chrome: shows whether the note floats or rests on the
/// desk, toggles it, and offers Translucent from its context menu. The note
/// window and the daily note window share it.
@MainActor final class PinControl: NSObject {
    let button: NSButton
    var onToggleFloat: () -> Void = {}
    var onToggleTranslucent: () -> Void = {}

    private static let name = "保持置顶"

    override init() {
        button = NSButton()
        button.translatesAutoresizingMaskIntoConstraints = false
        button.bezelStyle = .inline
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.contentTintColor = Appearance.chromeInk
        button.setAccessibilityLabel(PinControl.name)
        button.setAccessibilityRole(.button)
        super.init()
        button.target = self
        button.action = #selector(toggleFloat)
    }

    /// Redraw for the note's current state. The label stays the control's name;
    /// the state is its value, as the colour button does it.
    func update(level: NoteFloatLevel, translucent: Bool, symbolConfiguration: NSImage.SymbolConfiguration) {
        let floating = level == .floating
        let state = floating ? "在所有窗口上方显示" : "贴在桌面"
        let action = floating ? "点按可贴到桌面" : "点按可置顶"
        let image = NSImage(systemSymbolName: floating ? "pin.fill" : "pin", accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfiguration)
        image?.isTemplate = true
        button.image = image
        button.toolTip = "\(state)，\(action) (⌥⌘F)"
        button.setAccessibilityValue(floating ? "on" : "off")
        button.setAccessibilityHelp(action)

        let menu = NSMenu()
        let float = menu.addItem(withTitle: PinControl.name, action: #selector(toggleFloat), keyEquivalent: "f")
        float.keyEquivalentModifierMask = [.command, .option]
        float.target = self
        float.state = floating ? .on : .off
        let clear = menu.addItem(withTitle: "半透明", action: #selector(toggleTranslucent), keyEquivalent: "t")
        clear.keyEquivalentModifierMask = [.command, .option]
        clear.target = self
        clear.state = translucent ? .on : .off
        button.menu = menu
    }

    @objc private func toggleFloat() { onToggleFloat() }
    @objc private func toggleTranslucent() { onToggleTranslucent() }
}

/// What the menu bar switches and the key state add to a window's float level.
struct WindowPlacement: Equatable {
    var overFullScreen = true
    var hiddenFromScreenSharing = false
    /// A Desk window the person has summoned sits at the floating level while it
    /// is key, so it is not opened under the app in front. The stored level is
    /// not touched.
    var raisedWhileKey = false
}
