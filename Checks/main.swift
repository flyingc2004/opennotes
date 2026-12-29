#if DEBUG
import AppKit
import EventKit
@testable import StickyNotesKit

@MainActor final class TestSink: ReminderWriting {
    var saved = [ReminderPlan.Change]()
    var refuse = false
    func write(_ change: ReminderPlan.Change) throws -> ReminderLink {
        if refuse { throw ReminderIssue.verify }
        saved.append(change)
        return ReminderLink(row:change.item, due:change.due, id:change.old?.id ?? UUID().uuidString, end:change.end)
    }
}

@MainActor func run() throws {
    var tests = 0
    func check(_ passed: Bool, _ message: String) {
        if !passed { print("FAIL \(message)"); exit(1) }
        tests += 1
        print("PASS \(message)")
    }
    var config: [String: Any] = ["CFBundleIdentifier":"local.stickynotescn.desktop",
        "SUFeedURL":UpdateService.feed, "SUPublicEDKey": Data(repeating: 1, count: 32).base64EncodedString(),
        "SURequireSignedFeed":true, "SUVerifyUpdateBeforeExtraction":true, "SURequireFeedBundleIdentifier":true]
    check(UpdateService.configured(config), "signed OpenNotes channel configured")
    for key in Array(config.keys) {
        var incomplete = config
        incomplete[key] = nil
        check(!UpdateService.configured(incomplete), "missing update setting rejected " + key)
    }
    config["SUFeedURL"] = "https://example.invalid/appcast.xml"
    check(!UpdateService.configured(config), "unrelated feed rejected")
    let asset = "https://github.com/flyingc2004/opennotes/releases/download/v0.13.4/OpenNotes-0.13.4.zip"
    check(UpdateService.trustedAsset(URL(string:asset), version:"0.13.4"), "bound release URL")
    for invalid in [asset + "?query=1", asset.replacingOccurrences(of:"https:",with:"http:"),
                    asset.replacingOccurrences(of:"opennotes",with:"someotherrepo"),asset + ".pkg"] {
        check(!UpdateService.trustedAsset(URL(string:invalid), version:"0.13.4"), "invalid download location rejected")
    }
    check(!UpdateService.trustedAsset(URL(string:asset),version:"0.13.5"),"version and archive match")
    let cal = TimedTask.calendar()
    let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 14, minute: 5))!
    func task(_ body: String) -> TimedTask {
        let found = TimedTask.rows("- [ ] " + body)
        if found.count != 1 { print("FAIL parsing \(body)"); exit(1) }
        return found[0]
    }
    for (text, date) in [
        ("写报告 @15:30","2026-12-31 15:30"), ("写报告 @9:00","2027-01-01 09:00"),
        ("明细 @明天9点","2027-01-01 09:00"), ("会议 @后天下午3点半","2027-01-02 15:30"),
        ("@明天上午9点 去跑步","2027-01-01 09:00"), ("今天开会＠今天晚上8：05","2026-12-31 20:05"),
        ("取件 @2028-02-29 10:25","2028-02-29 10:25"), ("记账 @明天9点10分","2027-01-01 09:10"),
        ("发消息 @明天中午12点","2027-01-01 12:00"), ("跨年 @00:01","2027-01-01 00:01")
    ] {
        check(task(text).resolve(at: now).map { TimedTask.stamp($0) } == date, "date \(text)")
    }
    for text in ["取件 @24:00","取件 @15:78","取件 @2027-02-29 15:00","取件 @明天下午15点"] {
        check(task(text).resolve(at: now) == nil, "invalid \(text)")
    }
    let fence = String(repeating: Character(UnicodeScalar(96)),count:3)
    check(TimedTask.rows("普通文字 @15:30\n\(fence)\n- [ ] 代码 @明天9点\n\(fence)\n- [ ] someone@15:30").isEmpty, "skip plain text, code, email")
    check(TimedTask.rows("- [ ] 父任务\n  - [ ] 📮 子任务 @明天9点").first?.title == "📮 子任务", "nested emoji")
    check(TimedTask.rows("- [ ] 前缀 @明天9点 @15:30").isEmpty, "ambiguous")
    let line = "- [ ] 写报告 @明天9点"
    let original = TimedTask.rows(line)
    let create = ReminderPlan(before: [], after: original, existing: [], now: now)
    check(create.changes.count == 1 && create.changes[0].old == nil, "new item")
    let made = create.changes[0]
    let links = [ReminderLink(row: made.item, due: made.due, id: "local-fixture-id")]
    let passedMidnight = now.addingTimeInterval(23*3600)
    check(ReminderPlan(before: original, after: original, existing: links, now: passedMidnight).changes.isEmpty, "no duplicate next day")
    check(ReminderPlan(before: original, after: original, existing: [], now: now).changes.isEmpty, "never import unchanged tasks")
    let done = TimedTask.rows("- [x] 写报告 @明天9点")
    let complete = ReminderPlan(before: original, after: done, existing: links, now: passedMidnight)
    check(complete.changes.count == 1 && complete.changes[0].due == made.due && complete.changes[0].old?.id == links[0].id && complete.changes[0].item.done, "complete across midnight without moving due time")
    let checkedLink = ReminderLink(row:done[0], due:made.due, id:links[0].id)
    let undo = ReminderPlan(before: done, after: original, existing: [checkedLink], now: now)
    check(undo.changes.first?.item.done == false && undo.changes.first?.old?.id == links[0].id, "uncheck")
    check(ReminderPlan(before: [], after: done, existing: [], now: now).changes.isEmpty, "skip completed new rows")
    let renamed = ReminderPlan(before: original, after: [task("改标题 @明天9点")], existing: links, now: now)
    check(renamed.changes.first?.old?.id == links[0].id, "rename")
    let move = ReminderPlan(before: original, after: [task("写报告 @18:00")], existing: links, now: now)
    check(move.changes.first?.old?.id == links[0].id && move.changes.first?.due != made.due, "reschedule")
    check(ReminderPlan(before: original, after: [], existing: links, now: now).lost == 1, "never delete personal reminder")
    check(ReminderPlan(before: original, after: TimedTask.rows("其他\n"+line), existing: links, now: now).changes.isEmpty, "reorder")
    let duplicate = ReminderPlan(before: original, after: TimedTask.rows(line+"\n"+line), existing: links, now: now)
    check(duplicate.changes.count == 1 && duplicate.changes.first?.old == nil,"same title repeated")
    check(ReminderPlan(before: [], after:[task("今天开会 @今天10点")],existing:[],now:now).invalid == 1,"explicit past date")
    let reworked = ReminderPlan(before: original, after: [task("新标题 @16:00")], existing:links, now:now, forceLine:0)
    check(reworked.changes.first?.old?.id == links[0].id, "picker rename and reschedule together")
    let saved = try JSONEncoder().encode(links)
    let reloaded = try JSONDecoder().decode([ReminderLink].self, from: saved)
    check(reloaded == links,"persist linked ID and anchored date")
    for text in ["", "单行", "- 待办", "1. 待办", "- [x] 待办 @明天9点"] {
        guard let draft = ReminderDraft(text: text, caret: text.utf16.count) else { print("FAIL draft \(text)"); exit(2) }
        let revised = TimedTask.rows(draft.replacement("新任务", at: made.due))
        check(revised.count == 1 && revised[0].title == "新任务" && !revised[0].done, "picker \(text)")
    }
    check(ReminderDraft(text: "# 章节", caret: 1) == nil, "heading protected")
    let store = EKEventStore()
    let fixture = EKReminder(eventStore: store)
    AppleReminderWriter.apply(made, to: fixture)
    check(fixture.title == "写报告" && fixture.dueDateComponents?.date == made.due && fixture.startDateComponents?.date == made.due, "unsaved EventKit title, start and due")
    check(fixture.alarms?.count == 1 && fixture.alarms?.first?.absoluteDate == made.due, "unsaved EventKit date alarm")
    AppleReminderWriter.apply(complete.changes[0], to:fixture)
    check(fixture.isCompleted, "EventKit complete")
    AppleReminderWriter.apply(undo.changes[0], to:fixture)
    check(!fixture.isCompleted, "EventKit uncheck")
    AppleReminderWriter.apply(move.changes[0], to:fixture)
    check(fixture.alarms?.count == 1 && fixture.alarms?.first?.absoluteDate == move.changes[0].due, "EventKit update alarm without duplicate")
    let rangeRow = task("周会 @15:00-16:00")
    let rangePlan = ReminderPlan(before: [], after:[rangeRow], existing: [], now: now)
    check(rangePlan.changes.count == 1 && rangePlan.changes[0].isEvent, "only calendar for range")
    let addEvent = rangePlan.changes[0]
    check(TimedTask.stamp(addEvent.due) == "2026-12-31 15:00" && addEvent.end.map {TimedTask.stamp($0)} == "2026-12-31 16:00", "two endpoints")
    let rangeLink = ReminderLink(row:rangeRow, due:addEvent.due, id:"fixture-event", end:addEvent.end)
    let mixed = ReminderPlan(before:[],after: TimedTask.rows(line+"\n- [ ] 周会 @15:00-16:00"),existing:[],now:now)
    check(mixed.changes.map(\.isEvent) == [false,true],"mixed text dispatch")
    let checkedEvent = TimedTask.rows("- [x] 周会 @15:00-16:00")
    let mark = ReminderPlan(before: [rangeRow], after:checkedEvent, existing:[rangeLink], now:now)
    check(mark.changes.count == 1 && mark.changes[0].old?.id == rangeLink.id && mark.changes[0].completionOnly, "calendar completion updates an existing event")
    let legacy = ReminderLink(row:checkedEvent[0],due:rangeLink.due,id:rangeLink.id,end:rangeLink.end)
    let repair = ReminderPlan.checkedRepairs(rows:checkedEvent,links:[legacy])
    check(repair.count == 1 && repair[0].repair && repair[0].changesCompletion, "legacy checked calendar repair")
    check(ReminderPlan.checkedRepairs(rows:[],links:[legacy]).isEmpty, "ignore deleted lines")
    check(ReminderPlan.checkedRepairs(rows:checkedEvent,links:[legacy,legacy]).isEmpty, "skip ambiguous stale links")
    check(ReminderPlan.checkedRepairs(rows:[rangeRow],links:[legacy]).isEmpty, "do not reopen other records")
    check(ReminderPlan.checkedRepairs(rows:checkedEvent,links:[]).isEmpty,"never create an unlinked entry on repair")
    check(ReminderPlan.toggledBox(before:"😀\n- [ ] 开会 @明天9点",after:"😀\n- [x] 开会 @明天9点"),"flush a click immediately")
    check(ReminderPlan.toggledBox(before:"- [X] 报告 @15:30",after:"- [ ] 报告 @15:30"),"flush an uncheck immediately")
    check(!ReminderPlan.toggledBox(before:"- [ ] A",after:"- [x] B"),"ordinary editing remains coalesced")
    let oldRecord = EKEvent(eventStore:store)
    try CalendarWriter.apply(addEvent,to:oldRecord)
    let appliedMark = try CalendarWriter.apply(mark.changes[0],to:oldRecord)
    check(appliedMark == "✓ 周会" && oldRecord.title == appliedMark,"calendar completion checkmark")
    check(oldRecord.startDate == rangeLink.due && oldRecord.endDate == rangeLink.end,"event times preserved")
    var marked = legacy
    marked.markedTitle = appliedMark
    let persisted = try JSONDecoder().decode(ReminderLink.self, from: JSONEncoder().encode(marked))
    check(persisted == marked, "owned checkmark survives relaunch")
    let reopen = ReminderPlan(before:checkedEvent,after:[rangeRow],existing:[persisted],now:passedMidnight)
    check(reopen.changes.count == 1 && reopen.changes[0].due == rangeLink.due, "uncheck uses exact original event time")
    try CalendarWriter.apply(reopen.changes[0],to:oldRecord)
    check(oldRecord.title == "周会", "calendar uncheck removes only our mark")
    oldRecord.title = "✓ 我自己写的对勾"
    let kept = try CalendarWriter.apply(mark.changes[0],to:oldRecord)
    check(kept == nil && oldRecord.title == "✓ 我自己写的对勾", "no duplicated symbol")
    try CalendarWriter.apply(reopen.changes[0],to:oldRecord)
    check(oldRecord.title == "✓ 我自己写的对勾", "keep an externally edited calendar title")
    let repairReminder = ReminderPlan.checkedRepairs(rows:done,links:[checkedLink])
    check(repairReminder.count == 1, "forced repair matches a single reminder")
    fixture.isCompleted = false
    AppleReminderWriter.apply(repairReminder[0],to:fixture)
    check(fixture.isCompleted && fixture.completionDate != nil,"retry stale native reminder when binding was already checked")
    let restoredReminder = ReminderPlan(before:done,after:original,existing:[checkedLink],now:passedMidnight)
    AppleReminderWriter.apply(restoredReminder.changes[0],to:fixture)
    check(!fixture.isCompleted && fixture.completionDate == nil,"native uncheck clears completion date")


    check(ReminderPlan(before:[rangeRow],after:[rangeRow],existing:[rangeLink],now:passedMidnight).changes.isEmpty, "reopen calendar entry without duplicating")
    for (s,start,end) in [
        ("开会 @明天15:30-17:00","2027-01-01 15:30","2027-01-01 17:00"),
        ("@明天下午3点到4点 讨论","2027-01-01 15:00","2027-01-01 16:00"),
        ("下午茶 ＠后天下午2点半至3点15分","2027-01-02 14:30","2027-01-02 15:15"),
        ("评审 @2027-03-02 09:00 – 11:15","2027-03-02 09:00","2027-03-02 11:15"),
        ("晚班 @23:30-次日00:30","2026-12-31 23:30","2027-01-01 00:30"),
        ("备课 @08:00～10:30","2027-01-01 08:00","2027-01-01 10:30")
    ] {
        let entry = task(s)
        let begin = entry.resolve(at:now)!
        check(entry.isEvent && TimedTask.stamp(begin) == start && entry.endDate(starting:begin).map{TimedTask.stamp($0)} == end,s)
    }
    for s in ["@15:00-14:00","@15:00-15:00","@15:00-24:30","@15:00-16:60","@15:00-","@15:00-16:","@2027-02-29 15:00-16:00"] {
        let bad = TimedTask.rows("- [ ] 事项 " + s)
        let skipped = ReminderPlan(before:[],after:bad,existing:[],now:now)
        check(skipped.changes.isEmpty,"reject invalid range " + s)
    }
    let oldShape = try JSONSerialization.jsonObject(with:saved) as! [[String:Any]]
    check(oldShape.first?["end"] == nil && reloaded.first?.end == nil, "legacy reminder without end field")
    let historical = try JSONDecoder().decode([ReminderLink].self, from: JSONEncoder().encode([rangeLink]))
    check(historical == [rangeLink], "calendar id and time round trip")
    let event = EKEvent(eventStore:store)
    try CalendarWriter.apply(addEvent,to:event)
    check(event.title == "周会" && event.startDate == addEvent.due && event.endDate == addEvent.end && !event.isAllDay, "unsaved EventKit timed event")
    let revisedPlan = ReminderPlan(before:[rangeRow],after:[task("周会 @明天16:00-17:30")],existing:[rangeLink],now:now)
    check(revisedPlan.changes.first?.old?.id == "fixture-event", "same id after rescheduling")
    try CalendarWriter.apply(revisedPlan.changes[0],to:event)
    check(event.endDate.timeIntervalSince(event.startDate) == 5400,"event new duration")
    let renamedEvent = ReminderPlan(before:[rangeRow],after:[task("周会改名 @15:00-16:00")],existing:[rangeLink],now:now)
    check(renamedEvent.changes.first?.old?.id == "fixture-event", "same id after rename")
    let converted = ReminderPlan(before:[rangeRow],after:[task("周会 @16:00")],existing:[rangeLink],now:now)
    check(converted.changes.first?.old == nil && converted.changes.first?.isEvent == false, "never use calendar ID as a reminder")
    let draft = ReminderDraft(text:"- [ ] 周会 @15:00-16:00",caret:5)!
    check(draft.scheduled?.isEvent == true && draft.title == "周会" && draft.replacement("例会", at:addEvent.due, end:addEvent.end) == "- [ ] 例会 @2026-12-31 15:00-16:00", "picker interval round trip")

    let app = NSApplication.shared
    let controls = ScheduleControls(name:"测试", initial:addEvent.due, finish:addEvent.end)
    check(controls.isEvent && !controls.end.isHidden, "event mode")
    controls.start.dateValue = addEvent.due.addingTimeInterval(900)
    controls.startChanged()
    check(controls.end.dateValue == addEvent.end!.addingTimeInterval(900),"picker maintains duration")
    controls.mode.selectedSegment = 0
    controls.updateMode()
    check(!controls.isEvent && controls.end.isHidden && !controls.hint.isHidden, "single time mode")
    app.setActivationPolicy(.accessory)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("stickynotescn-check-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let noteStore = NoteStore(rootURL: directory)
    var note = Note.makeNew(frame: NSRect(x: 0, y: 0, width: 340, height: 300))
    note.content = "整理资料"
    noteStore.save(note)
    let wc = NoteWindowController(note: note, store: noteStore, onClosed: { _ in })
    wc.window?.contentView?.layoutSubtreeIfNeeded()
    check(wc.titleField.placeholderString == "标题" && wc.reminderButton.image != nil && wc.reminderButton.toolTip?.contains("提醒") == true, "Chinese note and bell")
    check(!wc.reminderButton.frame.intersects(wc.labelButton.frame) && wc.reminderButton.frame.width > 0,"button layout")
    let menu = NoteMenu(keyNote: { wc }).makeMenu()
    check(menu.item(withTitle:"设置提醒或日程…")?.keyEquivalent == "r" && menu.item(withTitle:"标签…") != nil,"Chinese keyboard menu")
    wc.textView.setSelectedRange(NSRange(location:0,length:0))
    _ = wc.textView.perform(.toggleTask)
    check(wc.noteDocument.buffer.content == "- [ ] 整理资料", "editor creates task")
    _ = wc.textView.perform(.toggleTask)
    check(wc.noteDocument.buffer.content == "- [x] 整理资料", "editor completes task")
    // Simulate the delegate path of a mouse click as well as the keyboard
    // shortcut. This temporary mapping never references the user's database.
    var testNote = Note.makeNew(frame:NSRect(x:0,y:0,width:340,height:340))
    testNote.content = "- [ ] 写报告 @明天9点\n- [ ] 周会 @15:00-16:00"
    noteStore.save(testNote)
    let w = NoteWindowController(note:testNote,store:noteStore,onClosed:{ _ in })
    let file = directory.appendingPathComponent("test-links.json")
    let rows = TimedTask.rows(testNote.content)
    check(rows.count == 2, "two linked rows in test fixture")
    let fixtures = [ReminderLink(row:rows[0],due:made.due,id:"r:456"),
                    ReminderLink(row:rows[1],due:rangeLink.due,id:"e:123",end:rangeLink.end)]
    try JSONEncoder().encode([testNote.id: fixtures]).write(to:file)
    let sink = TestSink()
    var pipeline = ReminderSync(checkFile:file,sink:sink)
    w.syncSchedule = { id, was, isNow in pipeline.edited(id,before:was,after:isNow) }
    w.textView.todoDelegate?.textViewDidToggleCheckbox(at: 2)
    check(sink.saved.count == 1 && sink.saved[0].old?.id == "r:456" && sink.saved[0].item.done,"click writes exact linked reminder immediately")
    let secondLine = (testNote.content as NSString).range(of:"周会").location
    w.textView.todoDelegate?.textViewDidToggleCheckbox(at:secondLine - 3)
    check(sink.saved.count == 2 && sink.saved.last?.old?.id == "e:123" && sink.saved.last?.item.done == true, "click writes exact linked calendar event")
    pipeline = ReminderSync(checkFile:file,sink:sink)
    w.textView.setSelectedRange(NSRange(location:5,length:0))
    _ = w.textView.perform(.toggleTask)
    check(sink.saved.count == 3 && sink.saved.last?.old?.id == "r:456" && sink.saved.last?.item.done == false, "keyboard unchecks reminder after restart")
    w.textView.setSelectedRange(NSRange(location:secondLine,length:0))
    _ = w.textView.perform(.toggleTask)
    check(sink.saved.count == 4 && sink.saved.last?.old?.id == "e:123" && sink.saved.last?.item.done == false, "keyboard unchecks event after restart")
    sink.refuse = true
    w.textView.todoDelegate?.textViewDidToggleCheckbox(at: 2)
    let stillPending = try JSONDecoder().decode([UUID:[ReminderLink]].self,from:Data(contentsOf:file))
    check(stillPending[testNote.id]?.first?.row.done == false,"failed write preserves last confirmed state")
    sink.refuse = false
    w.textView.todoDelegate?.textViewDidToggleCheckbox(at: 2)
    w.textView.todoDelegate?.textViewDidToggleCheckbox(at: 2)
    check(sink.saved.last?.item.done == true && sink.saved.last?.old?.id == "r:456", "retry after failure")
    w.replaceBody(range:NSRange(location:0,length:(w.textView.string as NSString).length),with:"")
    pipeline.finishEdits()
    check(sink.saved.last?.item.done == true, "immediate line removal preserves click")
    // Run the real native date picker on the isolated note, then cancel it
    // without creating a timed line or making a permission request.
    var foundPicker = false
    func descendants(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { descendants($0) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
        MainActor.assumeIsolated {
            if let root = NSApp.modalWindow?.contentView {
                let elements = descendants(root)
                foundPicker = elements.contains(where: { $0 is NSDatePicker }) &&
                    elements.compactMap({ $0 as? NSButton }).contains(where: { $0.title == "保存" })
            }
            NSApp.abortModal()
        }
    }
    wc.chooseReminderTime()
    check(foundPicker && !wc.choosingReminder && wc.noteDocument.buffer.content == "- [x] 整理资料", "modal picker and cancel")
    print("\(tests) checks passed. No access requested, no system reminder saved.")
}
do { try MainActor.assumeIsolated { try run() } } catch { print("FAIL \(error)"); exit(1) }
#else
print("Use swift run -c debug ReminderChecks to run the isolated checks.")
#endif
