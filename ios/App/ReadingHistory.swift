import Foundation

struct ListeningSlice {
    let date:Date
    let seconds:Double
}
enum ListeningIntervals {
    // Split using the local civil day, including daylight saving changes.
    static func split(from start:Date,to end:Date,calendar:Calendar = ReadingReviewLedger.calendar()) -> [ListeningSlice] {
        guard end > start else { return [] }
        let limit = min(end,start.addingTimeInterval(86400))
        var cursor=start, result:[ListeningSlice]=[]
        while cursor < limit {
            guard let day=calendar.dateInterval(of:.day,for:cursor),day.end>cursor else { break }
            let next=min(limit,day.end)
            result.append(ListeningSlice(date:cursor,seconds:next.timeIntervalSince(cursor)))
            cursor=next
        }
        return result
    }
}
struct ReadingDayActivity {
    let visits:[Visit]
    let readSeconds:Int
    let listenSeconds:Int
    var active:Bool { readSeconds>0 || listenSeconds>0 }
    var total:Int { readSeconds+listenSeconds }
    var articleIDs:Set<String> { Set(visits.map(\.id)) }
    init(visits:[Visit],legacyListening:Double=0) {
        self.visits=visits.filter{ $0.seconds>0 || ($0.listenSeconds ?? 0)>0 }
        readSeconds=self.visits.reduce(0){$0+max(0,$1.seconds)}
        let attributed=self.visits.reduce(0){$0+max(0,$1.listenSeconds ?? 0)}
        let legacy=legacyListening.isFinite && legacyListening>0 ? Int(min(legacyListening,86400)):0
        // Historical aggregate includes the attributed playback, not an additional duration.
        listenSeconds=max(attributed,legacy)
    }
}
struct ReadingMonthSummary {
    let days:Int
    let articles:Int
    let readSeconds:Int
    let listenSeconds:Int
    init(_ rows:[ReadingDayActivity]) {
        days=rows.filter(\.active).count
        articles=rows.reduce(into:Set<String>()){$0.formUnion($1.articleIDs)}.count
        readSeconds=rows.reduce(0){$0+$1.readSeconds}
        listenSeconds=rows.reduce(0){$0+$1.listenSeconds}
    }
}
enum ReadingHistory {
    static func calendar() -> Calendar {
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone = .current
        cal.firstWeekday=2
        return cal
    }
    static func month(_ date:Date,calendar:Calendar = ReadingHistory.calendar()) -> [Date?] {
        guard let start=calendar.dateInterval(of:.month,for:date)?.start,
              let days=calendar.range(of:.day,in:.month,for:start) else { return [] }
        let weekday=calendar.component(.weekday,from:start)
        let padding=(weekday-calendar.firstWeekday+7)%7
        var result=[Date?](repeating:nil,count:padding)
        result += (0..<days.count).map{calendar.date(byAdding:.day,value:$0,to:start)}
        while result.count%7 != 0 { result.append(nil) }
        return result
    }
}
