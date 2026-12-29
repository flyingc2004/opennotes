import AppKit
import EventKit

@MainActor protocol ReminderWriting {
    func write(_ change: ReminderPlan.Change) throws -> ReminderLink
}

enum ReminderIssue: String, LocalizedError {
    case noList = "请先在“提醒事项”中设置可写的默认列表。"
    case missing = "未找到已关联的提醒，请在“提醒事项”中确认。"
    case noAccess = "提醒列表不可写，请检查列表权限。"
    case verify = "完成状态未能确认，请稍后重试。"
    case unreadable = "关联记录读取失败。为避免重复，已暂停写入。"
    var errorDescription: String? { rawValue }
}

@MainActor
final class AppleReminderWriter: ReminderWriting {
    lazy var store = EKEventStore()
    private lazy var verifier = EKEventStore()

    static func apply(_ change: ReminderPlan.Change, to reminder: EKReminder) {
        if change.old?.row.title != change.item.title { reminder.title = change.item.title }
        if change.old?.due != change.due {
            let cal = TimedTask.calendar()
            var parts = cal.dateComponents([.year,.month,.day,.hour,.minute,.second], from: change.due)
            parts.calendar = cal
            parts.timeZone = cal.timeZone
            // Leave any other alarms added by the user intact.
            if let original = change.old?.due {
                for alarm in reminder.alarms ?? [] where alarm.absoluteDate == original {
                    reminder.removeAlarm(alarm)
                }
            }
            reminder.startDateComponents = parts
            reminder.dueDateComponents = parts
            if !(reminder.alarms ?? []).contains(where: { $0.absoluteDate == change.due }) {
                reminder.addAlarm(EKAlarm(absoluteDate: change.due))
            }
        }
        if change.changesCompletion && reminder.isCompleted != change.item.done {
            reminder.isCompleted = change.item.done
        }
    }

    func write(_ change: ReminderPlan.Change) throws -> ReminderLink {
        let reminder: EKReminder
        if let previous = change.old {
            guard previous.end == nil, let linked = previous.lookup(in: store) as? EKReminder else {
                throw ReminderIssue.missing
            }
            guard linked.calendar.allowsContentModifications else { throw ReminderIssue.noAccess }
            reminder = linked
        } else {
            guard let list = store.defaultCalendarForNewReminders(), list.allowsContentModifications
            else { throw ReminderIssue.noList }
            reminder = EKReminder(eventStore: store)
            reminder.calendar = list
        }
        Self.apply(change, to: reminder)
        do { try store.save(reminder, commit: true) }
        catch { store.reset(); throw error }
        let result = change.link(saved:reminder)
        if change.old != nil && change.changesCompletion {
            // Read the committed object from a separate store.
            verifier.reset()
            guard let stored = result.lookup(in: verifier) as? EKReminder,
                  stored.isCompleted == change.item.done else { throw ReminderIssue.verify }
        }
        return result
    }
}

@MainActor
final class ReminderSync {
    static let shared = ReminderSync()
    private let writer = AppleReminderWriter()
    private let toast = ToastController()
    private let preference = "cn.useSystemReminders"
    private var waitingForPermission = false
    private let calendarWriter = CalendarWriter()
    private var requested = Set<Bool>()
    var calendarEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "cn.useSystemCalendar") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "cn.useSystemCalendar") }
    }
    private var pending = [UUID:Edit]()
    private var timers = [UUID:Task<Void,Never>]()
    private var records = [UUID:[ReminderLink]]()
    private var loadFailed = false
    private let file: URL
    private struct Edit {
        var before: String
        var after: String
        var date: Date
        var forceLine: Int?
    }

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: preference) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: preference)
            if !newValue {
                timers.values.forEach { $0.cancel() }
                timers.removeAll()
                pending.removeAll()
            }
        }
    }

    #if DEBUG
    // Exercise the same editor → dispatch → disk checkpoint path with an
    // isolated store and an in-memory target, including denied-write cases.
    private var testSink: ReminderWriting?
    init(checkFile:URL, sink:ReminderWriting) {
        file = checkFile
        testSink = sink
        if let bytes = try? Data(contentsOf: file) {
            do { records = try JSONDecoder().decode([UUID:[ReminderLink]].self, from:bytes) }
            catch { loadFailed = true }
        }
    }
    #endif

    private func access(calendar: Bool) -> EKAuthorizationStatus {
        #if DEBUG
        if testSink != nil { return .fullAccess }
        #endif
        return EKEventStore.authorizationStatus(for:calendar ? .event : .reminder)
    }

    private func destination(for change: ReminderPlan.Change) -> ReminderWriting {
        #if DEBUG
        if let testSink { return testSink }
        #endif
        return change.isEvent ? calendarWriter : writer
    }

    private init() {
        file = Settings.systemLocalRootURL.appendingPathComponent("StickyNotesCN/reminder-links.json")
        if FileManager.default.fileExists(atPath: file.path) {
            do { records = try JSONDecoder().decode([UUID:[ReminderLink]].self, from: Data(contentsOf: file)) }
            catch { loadFailed = true }
        }
    }

    func notify(_ text: String) {
        #if DEBUG
        if testSink != nil { return }
        #endif
        toast.show(Toast(notice: text, now: Date()))
    }

    func dateForTask(_ task: TimedTask, in id: UUID) -> Date? {
        records[id]?.first { $0.row.title == task.title && $0.row.token == task.token }?.due
    }

    /// The editor supplies committed text only, never IME composition, note
    /// loading, URL captures, or a scan of the user's existing notes.
    func edited(_ id: UUID, before: String, after: String, forceLine: Int? = nil) {
        guard enabled, before != after || forceLine != nil else { return }
        if pending[id] == nil && !(before.contains("@") || before.contains("＠") ||
            after.contains("@") || after.contains("＠")) { return }
        let prior = pending[id]?.before ?? before
        pending[id] = Edit(before: prior, after: after, date: Date(), forceLine: forceLine)
        timers[id]?.cancel()
        if ReminderPlan.toggledBox(before:before, after:after) {
            timers[id] = nil
            flush(id)
            return
        }
        timers[id] = Task { @MainActor [weak self] in
            if forceLine == nil { try? await Task.sleep(nanoseconds: 1_600_000_000) }
            guard !Task.isCancelled, let self else { return }
            self.timers[id] = nil
            self.flush(id)
        }
    }

    func finishEdits() {
        for id in Array(pending.keys) { flush(id, exiting: true) }
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(records)
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    private func flush(_ id: UUID, exiting: Bool = false) {
        guard enabled, let edit = pending[id], exiting || !waitingForPermission else { return }
        if loadFailed { notify(ReminderIssue.unreadable.rawValue); return }
        let before = TimedTask.rows(edit.before)
        let after = TimedTask.rows(edit.after)
        let plan = ReminderPlan(before: before, after: after, existing: records[id] ?? [],
                                now: edit.date, forceLine: edit.forceLine)
        let relevant = plan.changes.filter { !$0.isEvent || calendarEnabled }
        let required = Set(relevant.map(\.isEvent))
        // Process permissions sequentially. A denial for one type must not
        // suppress valid writes for the other type in a multi-line paste.
        for isEvent in [false,true] where !exiting && required.contains(isEvent) {
            let status = access(calendar:isEvent)
            if (status == .notDetermined || status == .writeOnly) && !requested.contains(isEvent) {
                requestAccess(calendar: isEvent)
                return
            }
        }
        pending[id] = nil
        var saved = [ReminderPlan.Change]()
        var failure: String?
        do {
            if !plan.links.isEmpty && records[id] != plan.links { records[id] = plan.links; try save() }
            if !relevant.isEmpty {
                try save()
                for change in relevant {
                    let kind = change.isEvent ? "日历" : "提醒事项"
                    guard access(calendar:change.isEvent) == .fullAccess else {
                        failure = "\(kind)未授权，请从菜单栏打开“\(kind)设置”"
                        continue
                    }
                    do {
                        let destination = self.destination(for:change)
                        let fresh = try destination.write(change)
                        if let index = change.index { records[id]?[index] = fresh }
                        else { records[id, default: []].append(fresh) }
                        saved.append(change)
                    } catch {
                        failure = kind + "未同步：" + String(error.localizedDescription.prefix(45))
                        continue
                    }
                    try save()
                }
            }
        } catch {
            notify("无法保存关联记录：" + String(error.localizedDescription.prefix(36)))
            return
        }
        if let failure { notify(failure); return }
        if plan.invalid > 0 { notify("请检查时间是否已过，结束时间应晚于开始时间"); return }
        if relevant.count < plan.changes.count { notify("日历同步已暂停，可在“设置 → 通用”中开启"); return }
        if saved.count > 1 {
            let n = saved.filter(\.isEvent).count
            notify("已同步 \(saved.count - n) 条提醒、\(n) 个日程")
        } else if let change = saved.first {
            let date = String(TimedTask.stamp(change.due).dropFirst(5))
            let message: String
            if change.completionOnly {
                if change.isEvent { message = change.item.done ? "日程已标记 ✓" : "已移除日程完成标记" }
                else { message = change.item.done ? "提醒事项已完成" : "提醒事项已恢复" }
            } else if let end = change.end {
                let finish = String(TimedTask.stamp(end).suffix(5))
                let next = TimedTask.calendar().isDate(change.due, inSameDayAs: end) ? "" : "次日"
                message = (change.old == nil ? "已添加日程" : "已更新日程") + " · \(date)–\(next)\(finish)"
            } else {
                message = change.item.done ? "已完成提醒" :
                    (change.old == nil ? "已添加提醒 · \(date)" : "已更新提醒 · \(date)")
            }
            notify(message + (plan.lost > 0 ? "，原记录已保留" : "  \(String(change.item.title.prefix(14)))"))
        } else if plan.lost > 0 {
            notify("原提醒或日程已保留，如需取消请在系统应用中删除")
        } else if edit.forceLine != nil { notify("此时间已同步") }
    }

    /// Retry only checked rows that still have one exact, unambiguous link.
    /// No implicit migration: a user may have edited the calendar since 0.13.1.
    func retryChecked(_ windows:[UUID:NoteWindowController]) {
        guard enabled else { notify("请在“设置 → 通用”开启定时待办同步"); return }
        var jobs = [(UUID, ReminderPlan.Change)]()
        for (id, controller) in windows {
            guard let links = records[id], !controller.textView.hasMarkedText() else { continue }
            let rows = TimedTask.rows(controller.noteDocument.buffer.content)
            for change in ReminderPlan.checkedRepairs(rows:rows, links:links) where !change.isEvent || calendarEnabled {
                jobs.append((id,change))
            }
        }
        guard !jobs.isEmpty else {
            notify("没有可匹配的已勾选待办，已删除或未关联的行会跳过")
            return
        }
        let events = jobs.filter { $0.1.isEvent }.count
        let alert = NSAlert()
        alert.messageText = "重新同步已勾选的待办？"
        alert.informativeText = "将当前便签中 \(jobs.count - events) 条关联提醒标为已完成，为 \(events) 条关联日程添加 ✓ 标记。只更新已有记录，不创建、删除或改变时间。"
        alert.addButton(withTitle: "同步已勾选项")
        alert.addButton(withTitle: "取消")
        alert.window.level = .modalPanel
        NSApp.activate(ignoringOtherApps:true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        var ok = 0
        var problem: String?
        for (id, change) in jobs {
            guard let j = change.index, let old = change.old, let list = records[id], list.indices.contains(j),
                  list[j] == old, let controller = windows[id],
                  TimedTask.rows(controller.noteDocument.buffer.content).contains(change.item)
            else { problem = "便签刚刚发生更改，请重试"; continue }
            guard access(calendar:change.isEvent) == .fullAccess else {
                problem = change.isEvent ? "请从菜单栏“日历设置”授权" : "请从菜单栏“提醒事项设置”授权"
                continue
            }
            do {
                let destination = self.destination(for:change)
                let fresh = try destination.write(change)
                records[id]?[j] = fresh
                try save()
                ok += 1
            } catch { problem = String(error.localizedDescription.prefix(32)) }
        }
        if let problem { notify("已确认 \(ok)/\(jobs.count) 项，\(problem)") }
        else { notify("已确认 \(ok) 项完成状态") }
    }


    func connectIfNeeded(calendar: Bool = false) {
        guard enabled, !calendar || calendarEnabled,
              EKEventStore.authorizationStatus(for: calendar ? .event : .reminder) == .notDetermined else { return }
        requestAccess(calendar: calendar, explicit: true)
    }

    private func requestAccess(calendar: Bool, explicit: Bool = false) {
        guard !waitingForPermission else { return }
        waitingForPermission = true
        requested.insert(calendar)
        let response: @Sendable (Bool, Error?) -> Void = { [weak self] granted, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.waitingForPermission = false
                let name = calendar ? "日历" : "提醒事项"
                if granted {
                    if explicit { self.notify("已连接苹果\(name)") }
                } else {
                    self.notify("请在“隐私与安全性 → \(name)”中允许访问")
                }
                for id in Array(self.pending.keys) where self.timers[id] == nil { self.flush(id) }
            }
        }
        if calendar {
            calendarWriter.store.requestFullAccessToEvents(completion: response)
        } else {
            writer.store.requestFullAccessToReminders(completion: response)
        }
    }

    @objc func info() { showInfo(calendar: false) }
    @objc func calendarInfo() { showInfo(calendar: true) }

    private func showInfo(calendar: Bool) {
        let status = EKEventStore.authorizationStatus(for: calendar ? .event : .reminder)
        let name = calendar ? "日历" : "提醒事项"
        let active = enabled && (!calendar || calendarEnabled)
        let alert = NSAlert()
        alert.messageText = !active ? "\(name)同步已暂停" : status == .fullAccess ? "\(name)已连接" : "连接苹果\(name)"
        let how = calendar
            ? "时间段写入默认日历，例如\n- [ ] 项目讨论 @明天15:00-16:00\n- [ ] 夜跑 @23:30-次日00:15\n\n要更新已关联的日程，需要日历完全访问权限。勾选会给日程标题加上 ✓，取消勾选会移除该标记。"
            : "单个时间写入默认提醒列表，例如\n- [ ] 交报告 @明天9点\n- [ ] 取件 @15:30\n\n勾选和取消勾选会立即同步。时间段只写入日历。"
        alert.informativeText = how + "\n\n用 ⌘↩ 建立待办，按 ⇧⌘R 或点铃铛选择时间。编辑文字或时间可更新同类记录。删除、归档或切换类型时保留已有记录。可在“设置 → 通用”调整同步。"
        switch status {
        case .notDetermined: alert.addButton(withTitle: "请求访问")
        case .fullAccess: alert.addButton(withTitle: "打开\(name)")
        default: alert.addButton(withTitle: "打开隐私设置")
        }
        alert.addButton(withTitle: "关闭")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.level = .modalPanel
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        switch status {
        case .notDetermined: requestAccess(calendar: calendar, explicit: true)
        case .fullAccess:
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: calendar ? "com.apple.iCal" : "com.apple.reminders") {
                NSWorkspace.shared.open(url)
            }
        default:
            let destination = calendar ? "Privacy_Calendars" : "Privacy_Reminders"
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + destination) {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
