import Foundation

/// Parse a standalone @time at the beginning or end of a Markdown task.
/// All parsing is local. The original Markdown remains editable.
struct TimedTask: Equatable, Codable {
    let title: String
    let token: String
    let done: Bool
    let line: Int

    // One expression consumes both endpoints. The separator is only
    // recognized after a whole clock, so ISO date hyphens are unambiguous.
    private static let clockPattern = #"(?:(早上|上午|中午|下午|晚上)[ \t]*)?([0-9]{1,2})(?:[:：]([0-9]{2})|[点时](?:(半)|([0-9]{1,2})分?)?)"#
    static let tag = try! NSRegularExpression(pattern:
        #"[@＠][ \t]*(?:(今天|明天|后天|[0-9]{4}-[0-9]{2}-[0-9]{2})[ \t]*)?"# + clockPattern +
        #"(?:[ \t]*[-–—~～至到][ \t]*(次日)?[ \t]*"# + clockPattern + #")?"#)

    private var fields: [String] {
        let ns = token as NSString
        guard let match = Self.tag.firstMatch(in: token,range: NSRange(location: 0, length: ns.length)),
              match.range.length == ns.length else { return [] }
        return (0..<match.numberOfRanges).map {
            let r = match.range(at: $0)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }
    var isEvent: Bool {
        let f = fields
        return !f.isEmpty && !f[9].isEmpty
    }
    private static func clock(_ f: [String], at index: Int, inherited: String = "") -> (Int, Int)? {
        guard var hour = Int(f[index+1]), hour < 24 else { return nil }
        let period = f[index].isEmpty && hour < 12 ? inherited : f[index]
        let minute = Int(f[index+2]) ?? Int(f[index+4]) ?? (f[index+3] == "半" ? 30 : 0)
        guard minute < 60 else { return nil }
        if !period.isEmpty {
            guard (1...12).contains(hour) else { return nil }
            if ["下午","晚上"].contains(period) || (period == "中午" && hour < 11) {
                if hour < 12 { hour += 12 }
            } else if period != "中午" && hour == 12 { hour = 0 }
        }
        return (hour,minute)
    }

    func endDate(starting start: Date, zone: TimeZone = .current) -> Date? {
        let f = fields
        guard !f.isEmpty && !f[9].isEmpty,
              let (h,m) = Self.clock(f, at:8, inherited:f[7].isEmpty ? f[2] : "") else { return nil }
        let cal = Self.calendar(zone)
        guard let base = cal.date(byAdding:.day, value:f[7].isEmpty ? 0 : 1, to:start) else { return nil }
        var d = cal.dateComponents([.year,.month,.day], from:base)
        d.hour = h; d.minute = m; d.second = 0
        guard d.isValidDate(in:cal), let end = cal.date(from:d), end > start else { return nil }
        return end
    }

    static func split(_ source: String) -> (title: String, token: String)? {
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let ns = text as NSString
        let matches = tag.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard matches.count == 1, let m = matches.first else { return nil }
        let r = m.range
        // Never read a fenced example, inline code, URL or e-mail as a reminder.
        if r.location > 0 {
            guard NSMaxRange(r) == ns.length else { return nil }
            let left = ns.substring(to: r.location)
            if let c = left.last, c.isASCII && !c.isWhitespace && c != ")" && c != "]" { return nil }
            if left.filter({ $0 == Character(UnicodeScalar(96)) }).count % 2 == 1 { return nil }
        } else if NSMaxRange(r) < ns.length {
            let rest = ns.substring(from: NSMaxRange(r))
            let suffix = rest.trimmingCharacters(in: .whitespaces)
            if let c = suffix.first, c.isNumber || ":：.-—–~～至".contains(c) { return nil }
            if suffix.hasPrefix("到"), suffix.dropFirst().first?.isNumber == true { return nil }
        }
        return (ns.replacingCharacters(in: r, with: "").trimmingCharacters(in: .whitespacesAndNewlines),
                ns.substring(with: r))
    }

    static func rows(_ text: String) -> [TimedTask] {
        guard text.contains("@") || text.contains("＠") else { return [] }
        let ns = text as NSString
        let blocks = MarkdownBlocks(ns, allowsFrontmatter: false)
        return blocks.lines.enumerated().compactMap { number, row in
            guard row.isTask, let fields = split(ns.substring(with: row.contentRange)),
                  !fields.title.isEmpty else { return nil }
            return TimedTask(title: fields.title, token: fields.token, done: row.isChecked, line: number)
        }
    }

    static func calendar(_ zone: TimeZone = .current) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        return cal
    }

    static func stamp(_ date: Date, zone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar(zone)
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }

    /// Bare times use the next occurrence. Do not silently roll explicit dates forward.
    func resolve(at now: Date, zone: TimeZone = .current) -> Date? {
        let f = fields
        guard !f.isEmpty, let (hour, minute) = Self.clock(f, at:2) else { return nil }
        let day = f[1]
        let cal = Self.calendar(zone)
        let offset = day == "后天" ? 2 : day == "明天" ? 1 : 0
        guard let start = cal.date(byAdding: .day, value: offset, to: now) else { return nil }
        var d = cal.dateComponents([.year,.month,.day], from: start)
        if day.contains("-") {
            let ymd = day.split(separator: "-").compactMap { Int($0) }
            guard ymd.count == 3 else { return nil }
            d.year = ymd[0]; d.month = ymd[1]; d.day = ymd[2]
        }
        d.hour = hour; d.minute = minute; d.second = 0
        guard d.isValidDate(in: cal), let when = cal.date(from: d) else { return nil }
        if when <= now && day.isEmpty { return cal.date(byAdding: .day, value: 1, to: when) }
        return when
    }

    func sameItem(_ other: Self) -> Bool {
        title == other.title && token == other.token && done == other.done
    }
}

/// Links live in local app data only. No opaque IDs in the user's Markdown.
struct ReminderLink: Codable, Equatable {
    var row: TimedTask
    let due: Date
    let id: String
    var end: Date? = nil // Optional for 0.13.0 links
    var externalID: String? = nil
    var listID: String? = nil
    // Exact title that this app decorated. Never strip a user's own checkmark.
    var markedTitle: String? = nil
}

struct ReminderPlan {
    struct Change {
        let index: Int?
        let old: ReminderLink?
        let item: TimedTask
        let due: Date
        let end: Date?
        var isEvent: Bool { end != nil }
        var repair = false
        var changesCompletion: Bool { repair || old?.row.done != item.done }
        var completionOnly: Bool {
            guard let old else { return false }
            return old.row.title == item.title && old.row.token == item.token &&
                old.due == due && old.end == end && changesCompletion
        }
    }
    var changes: [Change] = []
    var invalid = 0
    var lost = 0
    var links: [ReminderLink]

    /// An explicit retry only works on an unambiguous, still-present binding.
    /// No creating, renaming, rescheduling or reopening from the repair menu.
    static func checkedRepairs(rows: [TimedTask], links: [ReminderLink]) -> [Change] {
        rows.compactMap { row in
            guard row.done else { return nil }
            func same(_ r: TimedTask) -> Bool { r.title == row.title && r.token == row.token }
            guard rows.filter(same).count == 1 else { return nil }
            let candidates = links.indices.filter { same(links[$0].row) && (links[$0].end != nil) == row.isEvent }
            guard candidates.count == 1, let j = candidates.first else { return nil }
            let link = links[j]
            return Change(index:j, old:link, item:row, due:link.due, end:link.end, repair:true)
        }
    }

    /// A checkbox click may immediately be followed by deleting the line. Don't
    /// delay an edit of the single character between the brackets like typing.
    static func toggledBox(before: String, after: String) -> Bool {
        let a = before as NSString, b = after as NSString
        guard a.length == b.length && a.length >= 3 else { return false }
        let offset = a.commonPrefix(with:after,options:.literal).utf16.count
        guard offset > 0, offset + 1 < a.length,
              a.character(at: offset-1) == 91, a.character(at: offset+1) == 93 else { return false }
        let old = a.character(at: offset), new = b.character(at: offset)
        guard (old == 32 && (new == 120 || new == 88)) || (new == 32 && (old == 120 || old == 88)) else { return false }
        return a.substring(from: offset+1) == b.substring(from: offset+1)
    }

    /// Exact matches take priority over renames. Reserve them first so a paste
    /// above a task, a reorder, and two tasks with the same title stay distinct.
    init(before: [TimedTask], after: [TimedTask], existing: [ReminderLink], now: Date, forceLine: Int? = nil) {
        links = existing
        var pairs = [Int:Int]()
        var used = Set<Int>()
        let eventRows = after.map(\.isEvent)
        let eventLinks = existing.map { $0.end != nil }
        for stage in 0...4 {
            for (i, item) in after.enumerated() where pairs[i] == nil {
                let possible = existing.indices.filter { j in
                    guard !used.contains(j), eventRows[i] == eventLinks[j] else { return false }
                    let previous = existing[j].row
                    switch stage {
                    case 0: return previous.sameItem(item)
                    case 1: return previous.title == item.title && previous.token == item.token
                    case 2: return previous.title == item.title && previous.line == item.line
                    case 3: return previous.token == item.token && previous.line == item.line &&
                        before.contains(where: { $0.line == previous.line && $0.sameItem(previous) })
                    default: return forceLine == item.line && previous.line == item.line &&
                        before.contains(where: { $0.line == previous.line && $0.sameItem(previous) })
                    }
                }
                if let j = possible.min(by: {
                    abs(existing[$0].row.line - item.line) < abs(existing[$1].row.line - item.line)
                }) { pairs[i] = j; used.insert(j) }
            }
        }
        var unmatched = before
        for (i, item) in after.enumerated() {
            let j = pairs[i]
            let old = j.map { existing[$0] }
            let match = unmatched.firstIndex(where: { item.sameItem($0) })
            if let match { unmatched.remove(at: match) }
            if let j, existing[j].row.sameItem(item) {
                links[j].row = item
                continue
            }
            if old == nil && (item.done || (match != nil && forceLine != item.line)) { continue }
            let unchanged = old?.row.token == item.token
            guard let due = unchanged ? old?.due : item.resolve(at: now), unchanged || due > now else {
                invalid += 1
                continue
            }
            let end = unchanged ? old?.end : item.endDate(starting: due)
            if item.isEvent {
                guard let finish = end, finish > due else { invalid += 1; continue }
            }
            changes.append(Change(index: j, old: old, item: item, due: due, end: end))
        }
        lost = existing.indices.filter { j in
            !used.contains(j) && before.contains(where: { $0.sameItem(existing[j].row) })
        }.count
    }
}
