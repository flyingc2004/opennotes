import EventKit
import Foundation

enum CalendarIssue: String, LocalizedError {
    case noCalendar = "请先在苹果日历中设置可写的默认日历。"
    case missing = "未找到这条关联日程，请在日历中确认。"
    case protected = "请在日历中编辑只读日程、重复日程或带参与者的日程。"
    case invalid = "结束时间必须晚于开始时间。"
    case verify = "未能确认日程标题已更新，请稍后重试。"
    var errorDescription: String? { rawValue }
}

extension ReminderLink {
    /// A full account sync can invalidate a local EventKit identifier.
    /// Recover only via a unique external identifier on the same list. Never
    /// update an arbitrary item based on a matching title or date.
    @MainActor func lookup(in store: EKEventStore) -> EKCalendarItem? {
        if let result = store.calendarItem(withIdentifier: id),
           result.calendarItemIdentifier == id,
           end == nil ? result is EKReminder : result is EKEvent { return result }
        guard let externalID, !externalID.isEmpty, let listID, !listID.isEmpty else { return nil }
        let matches = store.calendarItems(withExternalIdentifier: externalID).filter {
            $0.calendar.calendarIdentifier == listID &&
            $0.calendarItemExternalIdentifier == externalID &&
            (end == nil ? $0 is EKReminder : $0 is EKEvent)
        }
        return matches.count == 1 ? matches.first : nil
    }
}

extension ReminderPlan.Change {
    @MainActor func link(saved record: EKCalendarItem, markedTitle: String? = nil) -> ReminderLink {
        ReminderLink(row:item, due:due, id:record.calendarItemIdentifier, end:end,
                     externalID:record.calendarItemExternalIdentifier, listID:record.calendar.calendarIdentifier,
                     markedTitle:markedTitle)
    }
}

@MainActor
final class CalendarWriter: ReminderWriting {
    lazy var store = EKEventStore()
    private lazy var verifier = EKEventStore()

    /// Events have no native completion switch. Preserve changes made in the
    /// calendar when toggling a checkbox. Strip only a prefix we own.
    static func displayTitle(current: String, change: ReminderPlan.Change) -> (title:String, mark:String?) {
        let prefix = "✓ "
        let renamed = change.old?.row.title != change.item.title
        let managed = change.old?.markedTitle
        let original = renamed ? change.item.title : current
        if change.item.done {
            if original.hasPrefix(prefix) {
                return (original, !renamed && managed == current ? managed : nil)
            }
            return (prefix + original, prefix + original)
        }
        if !renamed && current == managed && current.hasPrefix(prefix) {
            return (String(current.dropFirst(prefix.count)), nil)
        }
        return (original, nil)
    }

    @discardableResult
    static func apply(_ change: ReminderPlan.Change, to event: EKEvent) throws -> String? {
        guard let end = change.end, end > change.due else { throw CalendarIssue.invalid }
        let rendered = displayTitle(current:event.title ?? change.item.title, change:change)
        if event.title != rendered.title { event.title = rendered.title }
        if change.old?.due != change.due || change.old?.end != end {
            event.isAllDay = false
            event.timeZone = TimeZone.current
            event.startDate = change.due
            event.endDate = end
        }
        return rendered.mark
    }

    func write(_ change: ReminderPlan.Change) throws -> ReminderLink {
        let event: EKEvent
        if let old = change.old {
            guard old.end != nil, let linked = old.lookup(in:store) as? EKEvent else { throw CalendarIssue.missing }
            guard linked.calendar.allowsContentModifications,
                  !linked.hasRecurrenceRules, !linked.isDetached, !linked.hasAttendees
            else { throw CalendarIssue.protected }
            event = linked
        } else {
            guard let cal = store.defaultCalendarForNewEvents, cal.allowsContentModifications
            else { throw CalendarIssue.noCalendar }
            event = EKEvent(eventStore: store)
            event.calendar = cal
        }
        let mark = try Self.apply(change, to: event)
        do { try store.save(event, span: .thisEvent, commit: true) }
        catch { store.reset(); throw error }
        let result = change.link(saved:event, markedTitle:mark)
        if change.old != nil && change.changesCompletion {
            verifier.reset()
            guard let stored = result.lookup(in: verifier) as? EKEvent, stored.title == event.title else {
                throw CalendarIssue.verify
            }
        }
        return result
    }
}
