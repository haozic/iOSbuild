import Foundation

/// Stable note IDs only. The ledger never contains quotations, article bodies,
/// thoughts, or other personal content.
struct ReadingReviewItem: Equatable, Identifiable {
    let id: String
    let created: Date
    let defaultPriority: Bool
}

struct ReadingReviewState: Codable, Equatable {
    var level = 0
    var due: String?
    var lastReview: String?
    var priority: Bool?
}

struct ReadingReviewLedger: Codable, Equatable {
    static let dailyLimit = 5
    static let intervals = [3,7,14,30,60]
    var schema = 1
    private(set) var states: [String:ReadingReviewState] = [:]
    private(set) var dailyCounts: [String:Int] = [:]

    static func calendar(timeZone:TimeZone = .current) -> Calendar {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = timeZone
        return cal
    }
    static func day(_ date:Date, calendar:Calendar = ReadingReviewLedger.calendar()) -> String {
        let parts = calendar.dateComponents([.year,.month,.day],from:date)
        return String(format:"%04d-%02d-%02d",parts.year ?? 0,parts.month ?? 0,parts.day ?? 0)
    }
    private static func validDay(_ value:String) -> Bool {
        let pieces = value.split(separator:"-")
        guard pieces.count == 3, pieces[0].count == 4,
              pieces[1].count == 2, pieces[2].count == 2,
              let y = Int(pieces[0]), let m = Int(pieces[1]), let d = Int(pieces[2]), y >= 1,
              let date = calendar(timeZone:TimeZone(secondsFromGMT:0)!).date(from:DateComponents(year:y,month:m,day:d)) else { return false }
        return day(date,calendar:calendar(timeZone:TimeZone(secondsFromGMT:0)!)) == value
    }

    var valid:Bool {
        schema == 1 && states.allSatisfy { key,value in
            !key.isEmpty && (0...Self.intervals.count).contains(value.level)
                && (value.due.map(Self.validDay) ?? true)
                && (value.lastReview.map(Self.validDay) ?? true)
        } && dailyCounts.allSatisfy { Self.validDay($0.key) && (0...Self.dailyLimit).contains($0.value) }
    }

    func completed(_ day:String) -> Int { dailyCounts[day] ?? 0 }
    func priority(_ item:ReadingReviewItem) -> Bool { states[item.id]?.priority ?? item.defaultPriority }
    func due(_ item:ReadingReviewItem,today:String) -> Bool {
        let state=states[item.id] ?? ReadingReviewState()
        return state.lastReview != today && (state.due == nil || state.due! <= today)
    }
    func interval(_ item:ReadingReviewItem,known:Bool) -> Int {
        guard known else { return 1 }
        let level = min(Self.intervals.count-1,max(0,states[item.id]?.level ?? 0))
        return Self.intervals[level]
    }
    func queue(_ items:[ReadingReviewItem],today:String) -> [ReadingReviewItem] {
        let remaining = max(0,Self.dailyLimit-completed(today))
        let sorted = items.filter { due($0,today:today) }.sorted { lhs,rhs in
            if priority(lhs) != priority(rhs) { return priority(lhs) }
            let left = states[lhs.id]?.due ?? "", right = states[rhs.id]?.due ?? ""
            if left != right { return left < right }
            if lhs.created != rhs.created { return lhs.created < rhs.created }
            return lhs.id < rhs.id
        }
        var seen = Set<String>()
        return Array(sorted.filter { seen.insert($0.id).inserted }.prefix(remaining))
    }

    /// Rating and daily count change together so a failed disk write cannot
    /// consume a review slot without saving the item's next due date.
    @discardableResult mutating func grade(_ item:ReadingReviewItem,known:Bool,at now:Date = Date(),calendar:Calendar = ReadingReviewLedger.calendar()) -> Bool {
        let today=Self.day(now,calendar:calendar)
        guard completed(today) < Self.dailyLimit, due(item,today:today),
              let next=calendar.date(byAdding:.day,value:interval(item,known:known),to:now) else { return false }
        var state=states[item.id] ?? ReadingReviewState()
        state.level=known ? min(Self.intervals.count,state.level+1):0
        state.due=Self.day(next,calendar:calendar)
        state.lastReview=today
        state.priority = !known
        states[item.id]=state
        dailyCounts[today]=completed(today)+1
        for key in dailyCounts.keys.sorted().dropLast(366) { dailyCounts.removeValue(forKey:key) }
        return true
    }

    mutating func merge(_ other:ReadingReviewLedger) {
        guard other.valid else { return }
        for (key,incoming) in other.states {
            if let existing = states[key] {
                if (incoming.lastReview ?? "") > (existing.lastReview ?? "") { states[key] = incoming }
            } else { states[key] = incoming }
        }
        for (day,count) in other.dailyCounts { dailyCounts[day] = max(dailyCounts[day] ?? 0,count) }
        for key in dailyCounts.keys.sorted().dropLast(366) { dailyCounts.removeValue(forKey:key) }
    }

    mutating func togglePriority(_ item:ReadingReviewItem) {
        var state=states[item.id] ?? ReadingReviewState()
        let flagged = !priority(item)
        state.priority=flagged
        if flagged { state.due=nil }
        // A note rated earlier today cannot be rated again just by flagging it.
        states[item.id]=state
    }
}
