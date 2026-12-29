import Foundation

func verifyNavigationHistory() throws {
    var calendar=Calendar(identifier:.gregorian)
    calendar.timeZone=TimeZone(identifier:"Asia/Shanghai")!
    calendar.firstWeekday=2
    let feb=calendar.date(from:DateComponents(year:2024,month:2,day:1))!
    let slots=ReadingHistory.month(feb,calendar:calendar)
    precondition(slots.compactMap{$0}.count==29 && slots.count%7==0)
    precondition(slots.prefix(3).allSatisfy{$0==nil})
    let start=calendar.date(from:DateComponents(year:2026,month:12,day:31,hour:23,minute:59,second:50))!
    let end=start.addingTimeInterval(20)
    let slices=ListeningIntervals.split(from:start,to:end,calendar:calendar)
    precondition(slices.count==2 && slices[0].seconds==10 && slices[1].seconds==10)
    precondition(calendar.component(.year,from:slices[1].date)==2027)
    precondition(ListeningIntervals.split(from:end,to:start,calendar:calendar).isEmpty)

    let article=Article(h:.available,t:"测试标题",u:"https://www.qstheory.cn/example",s:nil,a:nil,intro:nil,subtitle:nil,also:nil,y:2026,i:24)
    let row=Entry(source:.qs,article:article)
    let day=Records.key(start)
    var records=Records()
    records.visit(row,at:start)
    let empty=ReadingDayActivity(visits:Array(records.days[day]!.values))
    precondition(!empty.active && empty.articleIDs.isEmpty)
    records.listen(row,at:start,seconds:50)
    let heard=ReadingDayActivity(visits:Array(records.days[day]!.values),legacyListening:70)
    precondition(heard.readSeconds==0 && heard.listenSeconds==70 && heard.articleIDs.count==1)
    let summary=CheckinSummary.make(date:day,days:records.days,listening:[day:70])
    precondition(summary.active && summary.articles==1 && summary.listenSeconds==70)
    precondition(summary.week.count==7 && summary.week.last?.date==day && summary.week.last?.active==true)
    precondition(summary.week.dropLast().allSatisfy { !$0.active })
    records.visit(row,at:start,seconds:80)
    let mixed=ReadingDayActivity(visits:Array(records.days[day]!.values),legacyListening:45)
    precondition(mixed.listenSeconds==50 && mixed.total==130)
    let legacy=ReadingDayActivity(visits:[],legacyListening:100)
    precondition(legacy.active && legacy.articleIDs.isEmpty)
    let monthly=ReadingMonthSummary([heard,mixed,empty,legacy])
    precondition(monthly.days==3 && monthly.articles==1 && monthly.readSeconds==80 && monthly.listenSeconds==220)

    let old=try JSONDecoder().decode(Records.self,from:Data(#"{"favorites":[],"tags":{},"notes":[],"days":{},"positions":{}}"#.utf8))
    precondition(old.recentlyDeleted==nil && old.days.isEmpty)
    let mark=Mark(entry:row,paragraph:0,offset:0,quote:"测试")
    records.update(mark)
    records.addFavorite(row);records.tags[row.id]=["理论学习"];records.pinned=[row.id]
    records.trashMark(mark);records.trashFavorite(row)
    precondition(records.notes.isEmpty && records.favorites.isEmpty && records.recentlyDeleted?.count==2)
    let archived=try JSONDecoder().decode(Records.self,from:JSONEncoder().encode(records))
    precondition(archived.recentlyDeleted?.count==2)
    records.addFavorite(row)
    precondition(records.favorites.count==1 && records.tags[row.id]==["理论学习"] && records.pinned?.contains(row.id)==true)
    records.restoreDeleted("mark:"+mark.transferID)
    precondition(records.notes.count==1 && records.recentlyDeleted?.isEmpty==true)
    records.restoreDeleted("mark:"+mark.transferID)
    precondition(records.notes.count==1)
    records.trashMark(mark)
    var imported=Records();imported.update(mark)
    records.merge(imported)
    precondition(records.notes.isEmpty && records.recentlyDeleted?.count==1) // no accidental resurrection
    records.permanentDelete("mark:"+mark.transferID)
    precondition(records.recentlyDeleted?.isEmpty==true)
    print("Navigation/history: leap-month, local midnight, actual listening/read time, migration, trash restore and merge PASS")
}
