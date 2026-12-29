import AppKit
import KeyboardShortcuts

/// Known collisions between our default hotkeys and shortcuts people already
/// have muscle memory for.
///
/// Purely informational — nothing here changes behavior. The recorder in
/// Settings already lets any shortcut be rebound; what was missing was any
/// hint that a chord is contested, so the fix is a line of text rather than
/// a heuristic that guesses when to suppress a hotkey.
enum HotkeyAdvice {

    /// A human-readable description of a shortcut, e.g. "⌘⇧S".
    @MainActor
    static func describe(_ name: KeyboardShortcuts.Name) -> String? {
        KeyboardShortcuts.getShortcut(for: name)?.description
    }

    /// What else commonly uses this chord, or nil when it's uncontested.
    static func conflictNote(for shortcut: String?) -> String? {
        guard let shortcut = shortcut else { return nil }
        return knownConflicts[normalize(shortcut)]
    }

    /// Modifier glyphs in the order macOS renders them, so a chord matches
    /// however it was spelled. The table used to be keyed "⌘⇧S" while the
    /// shortcut recorder produces "⇧⌘S", and every lookup silently missed.
    private static let modifierOrder: [Character] = ["⌃", "⌥", "⇧", "⌘"]

    private static func normalize(_ shortcut: String) -> String {
        var modifiers: Set<Character> = []
        var key = ""
        for character in shortcut where !character.isWhitespace {
            if modifierOrder.contains(character) {
                modifiers.insert(character)
            } else {
                key.append(character)
            }
        }
        return String(modifierOrder.filter(modifiers.contains)) + key.uppercased()
    }

    /// Conflicts worth warning about: shortcuts that a *frontmost* app is
    /// likely to want, where a global hotkey silently wins and the user is
    /// left wondering why Save As stopped working.
    private static let knownConflicts: [String: String] = [
        "⇧⌘S": "许多应用使用此快捷键来“另存为”",
        "⇧⌘F": "与 Xcode 等编辑器中的“在项目中查找”冲突",
        "⇧⌘L": "部分浏览器使用此快捷键打开侧栏或下载列表",
        "⇧⌘H": "接近访达的隐藏快捷键",
        "⇧⌘N": "与访达中的“新建文件夹”冲突",
        "⇧⌘D": "部分应用用它来添加书签或制作替身",
        "⇧⌘T": "与浏览器的“重新打开关闭的标签页”冲突",
        "⇧⌘P": "与编辑器中的“命令面板”冲突"
    ]

    /// Global hotkeys are registered through Carbon's `RegisterEventHotKey`,
    /// which needs no Accessibility permission — the app used to warn about a
    /// permission it never required, on every launch, forever.
}
