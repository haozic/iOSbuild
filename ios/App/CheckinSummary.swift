import Foundation

struct CheckinSummary {
    let date: String
    let articles: Int
    let readSeconds: Int
    let listenSeconds: Int
    let streak: Int
    var week:[Day] = []
    struct Day:Identifiable { let date:String; let active:Bool; var id:String { date } }

    var active: Bool { readSeconds > 0 || listenSeconds > 0 }

    static func make(date: String, days: [String:[String:Visit]], listening: [String:Double]) -> Self {
        let calendar = Calendar(identifier:.gregorian)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier:"en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        var streak = 0
        func activity(_ day:String)->ReadingDayActivity {
            ReadingDayActivity(visits:Array((days[day] ?? [:]).values),legacyListening:listening[day] ?? 0)
        }
        if let selected = formatter.date(from:date), formatter.string(from:selected) == date {
            for index in 0..<3660 {
                guard let preceding = calendar.date(byAdding:.day,value:-index,to:selected) else { break }
                let day = formatter.string(from:preceding)
                guard activity(day).active else { break }
                streak += 1
            }
        }
        let values = activity(date)
        var result=Self(date:date, articles:values.articleIDs.count, readSeconds:values.readSeconds,listenSeconds:values.listenSeconds,streak:streak)
        if let selected=formatter.date(from:date) {
            result.week=(0...6).reversed().compactMap { index in
                guard let preceding=calendar.date(byAdding:.day,value:-index,to:selected) else { return nil }
                let key=formatter.string(from:preceding)
                return Day(date:key,active:activity(key).active)
            }
        }
        return result
    }

    static func highlights(_ notes: [Mark]) -> [Mark] {
        notes.filter { $0.unlined != true && !$0.quote.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
            .sorted { $0.created > $1.created }
    }
}
