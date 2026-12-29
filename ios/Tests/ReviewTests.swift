import Foundation

@main
struct ReviewTests {
    static func main() throws {
        var calendar=ReadingReviewLedger.calendar(timeZone:TimeZone(identifier:"America/Los_Angeles")!)
        calendar.firstWeekday=1
        let now=calendar.date(from:DateComponents(year:2026,month:3,day:7,hour:12))!
        let today=ReadingReviewLedger.day(now,calendar:calendar)
        precondition(today == "2026-03-07")
        let items=(0..<7).map { i in ReadingReviewItem(id:"note\(i)",created:now.addingTimeInterval(Double(i)),defaultPriority:i == 6) }
        var ledger=ReadingReviewLedger()
        precondition(ledger.valid)
        precondition(ledger.queue(items,today:today).map(\.id) == ["note6","note0","note1","note2","note3"])
        precondition(ledger.interval(items[0],known:true) == 3)
        precondition(ledger.grade(items[6],known:false,at:now,calendar:calendar))
        precondition(ledger.states["note6"]?.due == "2026-03-08") // DST transition
        precondition(ledger.states["note6"]?.priority == true)
        precondition(!ledger.grade(items[6],known:false,at:now,calendar:calendar))
        precondition(ledger.completed(today) == 1)
        for item in items.prefix(4) { precondition(ledger.grade(item,known:true,at:now,calendar:calendar)) }
        precondition(ledger.completed(today) == 5)
        precondition(ledger.queue(items,today:today).isEmpty)
        precondition(!ledger.grade(items[4],known:true,at:now,calendar:calendar))
        precondition(ledger.states["note0"]?.due == "2026-03-10")
        precondition(ledger.interval(items[0],known:true) == 7)
        ledger.togglePriority(items[0])
        precondition(ledger.priority(items[0]))
        precondition(!ledger.due(items[0],today:today)) // no second rating on same day
        let tomorrow=calendar.date(byAdding:.day,value:1,to:now)!
        let tomorrowKey=ReadingReviewLedger.day(tomorrow,calendar:calendar)
        precondition(ledger.completed(tomorrowKey) == 0)
        precondition(ledger.queue(items,today:tomorrowKey).first?.id == "note0")
        precondition(!ledger.queue(items.filter{$0.id != "note0"},today:tomorrowKey).contains{$0.id == "note0"})
        precondition(ledger.queue([items[6],items[6]],today:tomorrowKey).count == 1)
        let decoded=try JSONDecoder().decode(ReadingReviewLedger.self,from:JSONEncoder().encode(ledger))
        precondition(decoded == ledger && decoded.valid)
        var independent=ReadingReviewLedger()
        var date=now
        for (index,interval) in [3,7,14,30,60,60].enumerated() {
            precondition(independent.interval(items[0],known:true) == interval)
            precondition(independent.grade(items[0],known:true,at:date,calendar:calendar))
            precondition(independent.states["note0"]?.level == min(index+1,5))
            date=calendar.date(byAdding:.day,value:interval,to:date)!
            precondition(independent.states["note0"]?.due == ReadingReviewLedger.day(date,calendar:calendar))
        }
        precondition(independent.grade(items[0],known:false,at:date,calendar:calendar))
        precondition(independent.states["note0"]?.level == 0)
        precondition(independent.interval(items[0],known:true) == 3)
        print("PASS: review date/DST, daily limit, duplicate/deleted records, priority, interval progression and persistence")
    }
}
