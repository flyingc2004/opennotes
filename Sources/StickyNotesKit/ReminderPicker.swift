import AppKit

/// Work on one Markdown line. Edits go through the native undo stack.
struct ReminderDraft {
    let range: NSRange
    let line: Int
    let prefix: String
    let title: String
    let scheduled: TimedTask?

    init?(text: String, caret: Int) {
        let ns = text as NSString
        let blocks = MarkdownBlocks(ns, allowsFrontmatter: false)
        let index = blocks.lineIndex(at: min(caret, ns.length))
        guard blocks.lines.indices.contains(index) else { return nil }
        let row = blocks.lines[index]
        let start: Int
        switch row.kind {
        case .task, .ordered, .bullet:
            start = row.contentStart
            var marker = ns.substring(with: NSRange(location: row.range.location, length: start - row.range.location))
            if row.isTask {
                if let box = row.checkbox {
                    let offset = box.location - row.range.location
                    marker = (marker as NSString).replacingCharacters(in: NSRange(location: offset, length: 3), with: "[ ]")
                }
                if !marker.hasSuffix(" ") { marker += " " }
            } else { marker += "[ ] " }
            prefix = marker
        case .blank, .paragraph:
            start = row.range.location
            prefix = ns.substring(with: row.indent) + "- [ ] "
        default: return nil
        }
        range = row.range
        line = index
        let raw = ns.substring(with: NSRange(location: start, length: max(0,NSMaxRange(row.range) - start)))
            .trimmingCharacters(in: .whitespaces)
        let parsed = TimedTask.split(raw)
        title = parsed?.title ?? raw
        scheduled = parsed.map { TimedTask(title: $0.title, token: $0.token, done: row.isChecked, line: index) }
    }

    func replacement(_ name: String, at date: Date, end: Date? = nil) -> String {
        var text = "\(prefix)\(name) @\(TimedTask.stamp(date))"
        if let end {
            let day = TimedTask.calendar().isDate(date, inSameDayAs: end) ? "" : "次日"
            text += "-\(day)" + TimedTask.stamp(end).suffix(5)
        }
        return text
    }
}

@MainActor
final class ScheduleControls: NSView {
    let title = NSTextField(frame: NSRect(x: 0, y: 122, width: 312, height: 26))
    let mode = NSSegmentedControl(labels: ["提醒事项", "日历日程"], trackingMode: .selectOne, target: nil, action: nil)
    let start = NSDatePicker(frame: NSRect(x: 48, y: 41, width: 264, height: 28))
    let end = NSDatePicker(frame: NSRect(x: 48, y: 5, width: 264, height: 28))
    let endLabel = NSTextField(labelWithString: "结束")
    let hint = NSTextField(labelWithString: "仅设置一个时间，将添加到默认提醒列表。")
    var isEvent: Bool { mode.selectedSegment == 1 }
    var interval: TimeInterval

    init(name: String, initial: Date, finish: Date?) {
        interval = finish.map { $0.timeIntervalSince(initial) } ?? 3600
        super.init(frame: NSRect(x: 0,y: 0,width: 312,height: 150))
        title.stringValue = name
        title.placeholderString = "输入待办或日程名称"
        title.setAccessibilityLabel("待办或日程名称")
        title.usesSingleLineMode = true
        addSubview(title)
        mode.frame = NSRect(x: 0, y: 82, width: 312, height: 28)
        mode.segmentDistribution = .fillEqually
        mode.selectedSegment = finish == nil ? 0 : 1
        mode.target = self
        mode.action = #selector(updateMode)
        addSubview(mode)
        let startLabel = NSTextField(labelWithString: "开始")
        startLabel.frame = NSRect(x: 0, y: 46, width: 46, height: 20)
        endLabel.frame = NSRect(x:0, y:10, width:46, height:20)
        addSubview(startLabel)
        addSubview(endLabel)
        for picker in [start, end] {
            picker.datePickerStyle = .textFieldAndStepper
            picker.datePickerMode = .single
            picker.datePickerElements = [.yearMonthDay,.hourMinute]
            picker.locale = Locale(identifier: "zh_CN")
            picker.calendar = TimedTask.calendar()
            picker.setAccessibilityLabel(picker === start ? "开始时间" : "结束时间")
            addSubview(picker)
        }
        start.dateValue = initial
        end.dateValue = finish ?? initial.addingTimeInterval(interval)
        start.target = self
        start.action = #selector(startChanged)
        end.target = self
        end.action = #selector(endChanged)
        hint.font = NSFont.systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x:0, y:9, width:312, height:20)
        addSubview(hint)
        updateMode()
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc func updateMode() {
        endLabel.isHidden = !isEvent
        end.isHidden = !isEvent
        hint.isHidden = isEvent
    }
    @objc func startChanged() { end.dateValue = start.dateValue.addingTimeInterval(interval) }
    @objc func endChanged() {
        let duration = end.dateValue.timeIntervalSince(start.dateValue)
        if duration > 0 { interval = duration }
    }
}

@MainActor
extension NoteWindowController {
    @objc func chooseReminderTime() {
        let sync = ReminderSync.shared
        guard sync.enabled else {
            sync.notify("请在“设置 → 通用”开启定时待办同步")
            return
        }
        guard !choosingReminder else { return }
        choosingReminder = true
        defer { choosingReminder = false }
        let original = textView.string
        guard let draft = ReminderDraft(text: original, caret: textView.selectedRange().location) else {
            sync.notify("请把光标放在待办、普通文字或空行中")
            return
        }
        let now = Date()
        let initial = draft.scheduled.flatMap { sync.dateForTask($0, in: noteId) ?? $0.resolve(at: now) }
        let start = initial.flatMap { $0 > now ? $0 : nil } ?? now.addingTimeInterval(1800)
        let end: Date? = draft.scheduled?.isEvent == true
            ? (draft.scheduled?.endDate(starting: start) ?? start.addingTimeInterval(3600)) : nil
        let controls = ScheduleControls(name: draft.title, initial: start, finish: end)
        if !sync.calendarEnabled { controls.mode.setEnabled(false, forSegment: 1) }
        let alert = NSAlert()
        alert.messageText = "设置提醒或日程"
        alert.informativeText = "选一个时间加入提醒事项，或设置起止时间写入默认日历。"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        alert.accessoryView = controls
        alert.window.initialFirstResponder = controls.title
        alert.window.level = .modalPanel
        while alert.runModal() == .alertFirstButtonReturn {
            alert.window.makeFirstResponder(nil)
            let name = controls.title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            func minute(_ value: Date) -> Date {
                Date(timeIntervalSince1970: floor(value.timeIntervalSince1970/60)*60)
            }
            let when = minute(controls.start.dateValue)
            let until = controls.isEvent ? minute(controls.end.dateValue) : nil
            if name.isEmpty || name.contains("\n") || TimedTask.split(name) != nil {
                alert.informativeText = "请填写一行名称，时间在下方选择。"
                continue
            }
            if when <= Date() {
                alert.informativeText = "请选择未来的开始时间。"
                continue
            }
            if let until {
                let cal = TimedTask.calendar()
                let days = cal.dateComponents([.day], from:cal.startOfDay(for:when), to:cal.startOfDay(for:until)).day ?? 2
                if until <= when || days > 1 {
                    alert.informativeText = "结束时间须晚于开始时间，并在当天或次日。"
                    continue
                }
                if !sync.calendarEnabled { sync.notify("请先在设置中开启日历同步"); return }
            }
            guard original == textView.string else {
                sync.notify("便签已被修改，请重新选择时间")
                return
            }
            let line = draft.replacement(name, at: when, end: until)
            let expected = (original as NSString).replacingCharacters(in: draft.range, with: line)
            guard TimedTask.rows(expected).contains(where: { $0.line == draft.line && $0.title == name && $0.isEvent == controls.isEvent }) else {
                alert.informativeText = "这行无法识别为待办，请去掉多余的时间或格式。"
                continue
            }
            if expected != original { replaceBody(range: draft.range, with: line) }
            guard textView.string == expected else { sync.notify("编辑失败，请重试"); return }
            textView.setSelectedRange(NSRange(location: draft.range.location + line.utf16.count, length: 0))
            window?.makeFirstResponder(textView)
            sync.edited(noteId, before: original, after: expected, forceLine: draft.line)
            return
        }
    }
}
