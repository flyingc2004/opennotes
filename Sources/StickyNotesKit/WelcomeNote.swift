import KeyboardShortcuts
import Foundation

/// The note a brand-new install opens with.
///
/// A first launch that shows an empty screen is indistinguishable from one
/// that failed. This is a real note — editable, archivable, deletable like any
/// other — that happens to explain the hotkeys.
enum WelcomeNote {
    /// Written once ever, tracked in `UserDefaults` rather than by looking for
    /// notes on disk: a user who deletes it should not get it back, and one
    /// who already has notes should never have seen it.
    private static let shownKey = "didShowWelcomeNote"

    /// The note made on this Mac, kept while its checklist is still being
    /// ticked off. Removed once all four tasks are done, or the note is gone.
    static let noteIDKey = "welcomeNoteID"

    /// Create the welcome note if this install has never shown one and the
    /// store is empty. Returns it, or nil when nothing should be created.
    static func makeIfNeeded(
        store: NoteStore,
        defaults: UserDefaults,
        now: Date = Date()
    ) -> Note? {
        guard !defaults.bool(forKey: shownKey) else { return nil }
        defaults.set(true, forKey: shownKey)

        // Someone upgrading from an older build already has notes; dropping a
        // welcome note on their desk would be noise.
        guard store.loadActive().isEmpty, store.loadArchived().isEmpty else { return nil }
        // A second Mac whose vault has not finished downloading lists no notes, yet the
        // folders are not empty: a note written here would be a file the first Mac
        // never made, in a vault it is typing in.
        guard !store.holdsAnyFile() else { return nil }

        let note = Note(
            id: UUID(),
            title: "欢迎使用便签",
            content: body,
            width: 340, height: 410,
            color: .yellow,
            labels: [],
            floatLevel: .floating,
            createdAt: now,
            updatedAt: now
        )
        store.save(note)
        defaults.set(note.id.uuidString, forKey: noteIDKey)
        return note
    }

    /// The four things the checklist asks for.
    enum Step: CaseIterable {
        case newNote, findNote, hideLabel, collapse

        /// Words of the task's line that no chord or edit of the rest changes.
        var phrase: String {
            switch self {
            case .newNote: return "新建便签"
            case .findNote: return "查找便签"
            case .hideLabel: return "从菜单栏隐藏标签"
            case .collapse: return "折叠便签"
            }
        }
    }

    /// Where a step's task is in `text`: the line without its newline, the one
    /// character between the brackets, and whether it is ticked.
    struct TaskLine: Equatable {
        let line: NSRange
        let box: NSRange
        let isChecked: Bool
    }

    static func taskLine(for step: Step, in text: String) -> TaskLine? {
        guard let regex = try? NSRegularExpression(
            pattern: #"^([ \t]*-[ \t]\[)([ xX])(\][ \t]?)(.*)$"#, options: [.anchorsMatchLines]
        ) else { return nil }
        let ns = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard ns.substring(with: match.range(at: 4)).contains(step.phrase) else { continue }
            let box = match.range(at: 2)
            return TaskLine(line: match.range, box: box, isChecked: ns.substring(with: box) != " ")
        }
        return nil
    }

    /// True when every one of the four tasks is in the note and ticked.
    static func allTasksChecked(in text: String) -> Bool {
        Step.allCases.allSatisfy { taskLine(for: $0, in: text)?.isChecked == true }
    }

    /// The offer made once the checklist is done. A line in the note, so there
    /// is no window to answer and nothing to miss.
    static let doneLine = "全部完成！你可以按 ⌘W 归档这张便签。"

    /// Exposed so a test can check the shortcuts stay in sync with the ones
    /// the app actually registers. Chords are read from the live bindings
    /// rather than spelled out, so a rebind before first launch can't leave
    /// the note describing keys that do nothing.
    static var body: String { bodyText() }

    static func bodyText(
        newNote: String = describe(.newNote, default: "⌘⇧S"),
        find: String = describe(.quickSwitcher, default: "⌘⇧F")
    ) -> String {
        """
    这张便签可以自由编辑。试试下面的操作。

    - [ ] 按 **\(newNote)** 新建便签
    - [ ] 按 **\(find)** 查找便签
    - [ ] 在便签中输入 #标签，再从菜单栏隐藏标签
    - [ ] 连按两次顶栏，折叠便签

    按 **⌘↩** 把文字变成待办，在行尾输入 `@明天9点` 即可设置提醒。写时间段可添加日历日程。按 **⇧⌘R** 选择起止时间。

    **⌘K** 查看命令，**⌥⌘F** 切换置顶，**⌥⌘U** 查看 Markdown 源码。
    """
    }

    private static func describe(_ name: KeyboardShortcuts.Name, default fallback: String) -> String {
        KeyboardShortcuts.getShortcut(for: name).map(String.init(describing:)) ?? fallback
    }
}
