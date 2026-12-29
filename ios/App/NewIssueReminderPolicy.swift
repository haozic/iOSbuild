import Foundation

/// A notification refers to a newly published issue, not a metadata revision or a new article.
struct NewIssueStamp: Codable, Equatable, Comparable {
    let year: Int
    let number: Int

    init?(latest: [Int], kind: String) {
        guard latest.count == 2, (1900...2200).contains(latest[0]) else { return nil }
        let y = latest[0], n = latest[1]
        switch kind {
        case "newspaper":
            let month = n / 100, day = n % 100
            guard (1...12).contains(month), (1...31).contains(day) else { return nil }
            let cal = Calendar(identifier: .gregorian)
            guard let date = cal.date(from: DateComponents(year: y, month: month, day: day)),
                  cal.component(.year, from: date) == y,
                  cal.component(.month, from: date) == month,
                  cal.component(.day, from: date) == day else { return nil }
        case "collection":
            guard (1...12).contains(n) else { return nil }
        case "magazine":
            guard (1...999).contains(n) else { return nil }
        default:
            return nil
        }
        year = y
        number = n
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.year != rhs.year ? lhs.year < rhs.year : lhs.number < rhs.number
    }

    func label(kind: String) -> String {
        if kind == "newspaper" { return "\(year)年\(number / 100)月\(number % 100)日" }
        if kind == "collection" { return "\(year)年\(number)月" }
        return "\(year)年第\(number)期"
    }
}

struct NewIssueAnnouncement: Equatable {
    let sourceID: String
    let title: String
    let kind: String
    let stamp: NewIssueStamp

    var identifier: String { "new-issue-\(sourceID)-\(stamp.year)-\(stamp.number)" }
    var label: String { stamp.label(kind: kind) }
}

/// Only locally opted-in and currently visible/shelf-selected sources may announce.
/// When a source goes inactive, discard its baseline; on reactivation the first
/// observation seeds it without flooding the user with past issues.
struct NewIssueReminderState: Codable, Equatable {
    private(set) var selected: Set<String> = []
    private(set) var baseline: [String: NewIssueStamp] = [:]

    mutating func set(_ id: String, enabled: Bool, latest: NewIssueStamp? = nil) {
        if enabled {
            if selected.insert(id).inserted { baseline[id] = latest }
        } else {
            selected.remove(id)
            baseline.removeValue(forKey: id)
        }
    }

    /// Call only for an authoritative, successfully validated network manifest.
    /// Advance baselines even while system notifications are disabled: regranting
    /// permission must not replay issues that were published while muted.
    mutating func observe(_ available: [NewIssueAnnouncement], permitted: Bool) -> [NewIssueAnnouncement] {
        let active = Set(available.map(\.sourceID)).intersection(selected)
        baseline = baseline.filter { active.contains($0.key) }
        var announced: [NewIssueAnnouncement] = []
        for issue in available where active.contains(issue.sourceID) {
            let previous = baseline[issue.sourceID]
            if let previous, issue.stamp <= previous { continue } // rollback or same edition
            baseline[issue.sourceID] = issue.stamp
            if previous != nil && permitted { announced.append(issue) }
        }
        return announced
    }
}
