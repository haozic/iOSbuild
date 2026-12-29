import Foundation

func verifyNewIssueReminderPolicy() throws {
    func stamp(_ y: Int, _ n: Int, _ kind: String = "magazine") -> NewIssueStamp {
        NewIssueStamp(latest: [y, n], kind: kind)!
    }
    func issue(_ id: String, _ y: Int, _ n: Int, _ kind: String = "magazine") -> NewIssueAnnouncement {
        NewIssueAnnouncement(sourceID: id, title: id, kind: kind, stamp: stamp(y, n, kind))
    }

    precondition(NewIssueStamp(latest: [2025, 229], kind: "newspaper") == nil)
    precondition(NewIssueStamp(latest: [2024, 229], kind: "newspaper") != nil)
    precondition(NewIssueStamp(latest: [2026, 1301], kind: "newspaper") == nil)
    precondition(NewIssueStamp(latest: [2026, 13], kind: "collection") == nil)
    precondition(stamp(2026, 1229, "newspaper").label(kind: "newspaper") == "2026年12月29日")

    var s = NewIssueReminderState()
    precondition(s.observe([issue("qs", 2026, 24)], permitted: true).isEmpty)
    s.set("qs", enabled: true)
    precondition(s.observe([issue("qs", 2026, 24), issue("policy", 2026, 11)], permitted: true).isEmpty)
    let next = issue("qs", 2027, 1)
    precondition(s.observe([next], permitted: true) == [next])
    precondition(s.observe([next], permitted: true).isEmpty)
    precondition(s.observe([issue("qs", 2026, 24)], permitted: true).isEmpty)
    precondition(s.observe([next], permitted: true).isEmpty)
    s.set("policy", enabled: true, latest: stamp(2026, 11))
    let policy = issue("policy", 2026, 12)
    precondition(s.observe([next, policy], permitted: true) == [policy])
    precondition(s.observe([issue("qs", 2027, 2), policy], permitted: false).isEmpty)
    precondition(s.observe([issue("qs", 2027, 2), policy], permitted: true).isEmpty)
    // Withdrawing source visibility from the validated manifest prevents notifications.
    precondition(s.observe([policy], permitted: true).isEmpty)
    precondition(s.baseline["qs"] == nil)
    precondition(s.observe([issue("qs", 2027, 4), policy], permitted: true).isEmpty)
    s.set("qs", enabled: false)
    precondition(s.observe([issue("qs", 2027, 5), policy], permitted: true).isEmpty)
    precondition(!s.selected.contains("qs"))
    let encoded = try JSONEncoder().encode(s)
    let restored = try JSONDecoder().decode(NewIssueReminderState.self, from: encoded)
    precondition(restored == s)
    precondition(policy.identifier == "new-issue-policy-2026-12")
    print("NewIssueReminderPolicy: opt-in, dedup, rollback, inactive/re-enabled sources, date validity and persistence PASS")
}
