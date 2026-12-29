import SwiftUI

struct FindPage: View {
    let initialSource: Publication?
    @State private var number:Int
    init(source:Publication? = nil,year:Int = 0,number:Int = 0) {
        _number = State(initialValue:number)
        _year = State(initialValue:year)
        initialSource = source
        _filter = State(initialValue:source?.id ?? "")
    }
    @EnvironmentObject private var store: Personal
    @EnvironmentObject private var registry: PublicationDatesStore
    @State private var query = ""
    @AppStorage("sources") private var sources = allSources
    @State private var filter = ""
    @State private var scope = 0
    @State private var year = 0
    @State private var snippets:[String:String] = [:]
    @State private var history:[String] = UserDefaults.standard.stringArray(forKey:"queries") ?? []
    @State private var scanned = 0
    private var term:String { query.trimmingCharacters(in:.whitespacesAndNewlines) }
    @State private var local:[Issue] = []
    private var eligible:[Issue] { local.filter { (number == 0 || $0.number == number) && (year == 0 || year == $0.year) && (filter.isEmpty || filter == $0.source.id) } }
    private var signature:String { [query,String(scope),String(year),filter,sources,registry.current?.version ?? "",token.uuidString,String(store.downloads.count),String(number)].joined(separator:"|") }
    @State private var target:Entry?
    @State private var hits: [Publication: [Entry]] = [:]
    @State private var failed = [String]()
    @State private var busy = false
    @State private var token = UUID()
    @State private var limits = [Publication: Int]()
    var body: some View {
        List {
            Menu {
                Picker("范围",selection:$scope) {
                    ForEach(Array(["篇名、作者及栏目","篇名","作者","栏目","离线全文","收藏文章","笔记"].enumerated()),id:\.offset) { i,title in Text(title).tag(i) }
                }
                Picker("阅读源",selection:$filter) {
                    Text("全部").tag("")
                    ForEach((scope >= 4 ? Publication.knownCases : Publication.allCases.filter { enabled(sources,$0) })) { source in Text(source.name).tag(source.id) }
                }
                Picker("年份",selection:$year) {
                    Text("全部年份").tag(0)
                    ForEach(Array((2012...max(2012,Calendar.current.component(.year,from:Date()))).reversed()),id:\.self) { Text(String($0)).tag($0) }
                }
            } label: {
                Label([["篇名、作者及栏目","篇名","作者","栏目","离线全文","收藏文章","笔记"][scope],
                       Publication(rawValue:filter)?.name ?? "全部刊物",year == 0 ? "" : String(year)].filter { !$0.isEmpty }.joined(separator:" · "),systemImage:"slider.horizontal.3")
            }
            if number > 0,let source = initialSource {
                Button("本期 · " + Issue(source:source,year:year,number:number,count:0,articles:[]).label + "  ×") { number = 0 }
            }
            if scope == 4 { NavigationLink("本地全文 · 可查 \(eligible.count) 期") { OfflinePage() } }
            if term.isEmpty && !history.isEmpty {
                Section("最近搜索") {
                    ForEach(history,id:\.self) { value in Button(value) { query = value } }
                    Button("清除搜索记录") { history = []; UserDefaults.standard.removeObject(forKey:"queries") }
                }
            }
            if busy { ProgressView(scope == 4 ? "已搜索 \(scanned) 期" : "正在搜索") }
            if !failed.isEmpty {
                Button("重试 · " + failed.joined(separator: "、")) { token = UUID() }
            }
            if !busy && hits.isEmpty && scope != 6 {
                Text(query.isEmpty ? (scope == 4 ? "搜索随包、缓存和已下载的正文" : "输入关键词") : "没有找到匹配文章")
                    .foregroundStyle(Color.detailText)
            }
            if scope == 6 && !term.isEmpty {
                let notes = store.records.notes.filter { m in
                    (number == 0 || m.entry.article.i == number) && (filter.isEmpty || m.entry.source.id == filter) && (year == 0 || m.entry.article.y == year) &&
                    (m.quote.localizedStandardContains(term) || m.note.localizedStandardContains(term) || m.entry.matches(term))
                }
                if notes.isEmpty { Text("没有匹配的笔记") }
                ForEach(notes) { ArticleLink(entry:$0.entry,mark:$0) }
            }
            ForEach(hits.keys.sorted { $0.name < $1.name }) { source in
                if let rows = hits[source], !rows.isEmpty {
                    Section(source.name + " · \(rows.count) 篇") {
                        let limit = limits[source] ?? 15
                        ForEach(Array(rows.prefix(limit))) { row in
                            ArticleLink(entry:row,query:term,snippet:snippets[row.id] ?? "")
                                .contextMenu {
                                    Button("前往所在期次",systemImage:"list.bullet") { target = row }
                                }
                                .onAppear { if rows.count > limit && row.id == rows[limit-1].id { limits[source] = limit + 20 } }
                        }
                        if rows.count > limit {
                            Button("查看更多") { limits[source] = limit + 20 }
                        }
                    }
                }
            }
        }.navigationTitle("搜索")
        .navigationDestination(isPresented:Binding(get:{ target != nil },set:{ if !$0 { target = nil } })) {
            if let target { Catalog(source:target.source,version:Library.stamp,target:target) }
        }
        .onChange(of:sources) { _,_ in filter = "" }
        .onChange(of:registry.current?.version) { _,_ in
            if scope < 4 && !filter.isEmpty && !Publication.allCases.contains(where:{$0.id == filter}) { filter = "" }
        }
        .onChange(of:filter) { _,_ in number = 0 }
        .onChange(of:year) { _,_ in number = 0 }
        .searchable(text:$query,prompt:scope == 4 ? "搜索本地正文" : "输入关键词")
        .onSubmit(of:.search) {
            guard !term.isEmpty else { return }
            history = Array(([term]+history.filter { $0 != term }).prefix(10))
            UserDefaults.standard.set(history,forKey:"queries")
        }
        .task(id:signature) { await run() }
    }
    private func run() async {
            let term = self.term
            hits = [:]; failed = []; limits = [:]; snippets = [:]; scanned = 0
            if scope == 4 {
                let list = await ReadingCache.shared.searchable(store.downloads)
                guard !Task.isCancelled else { return }
                local = list
            }
            busy = !term.isEmpty && scope != 6
            guard busy else { return }
            do { try await Task.sleep(for:.milliseconds(350)) } catch { return }
            if scope == 4 {
                let issues = eligible
                for (i,issue) in issues.enumerated() {
                    if Task.isCancelled { return }
                    do {
                        let rows = try await Task.detached(priority:.utility) { try SearchIndex.search(issue,term) }.value
                        if Task.isCancelled { return }
                        for row in rows {
                            snippets[row.entry.id] = row.snippet
                            hits[issue.source,default:[]].append(row.entry)
                        }
                    } catch { if !Task.isCancelled && !failed.contains(issue.source.name) { failed.append(issue.source.name) } }
                    if i%10 == 0 { scanned = i+1 }
                }
            } else if scope == 5 {
                let favorites = store.records.favorites.filter { (number == 0 || $0.article.i == number) && (filter.isEmpty || filter == $0.source.id) && (year == 0 || $0.article.y == year) && $0.matches(term) }
                hits = Dictionary(grouping:favorites,by:\.source)
            } else {
                let selectedYear = year
                await withTaskGroup(of: (Publication, [Entry]?).self) { group in
                    for source in Publication.allCases where enabled(sources,source) && (filter.isEmpty || source.id == filter) {
                        group.addTask { (source, try? await Library.search(source, query: term,year:selectedYear)) }
                    }
                    for await (source, rows) in group {
                        if Task.isCancelled { return }
                        if let rows {
                            let matches = rows.filter { row in
                                let fields = ["",row.article.t,row.article.author,row.article.section]
                                return (number == 0 || row.article.i == number) && (year == 0 || row.article.y == year) && (scope == 0 || (scope < 4 && fields[scope].localizedStandardContains(term)))
                            }
                            if !matches.isEmpty { hits[source] = matches }
                        } else { failed.append(source.name) }
                    }
                }
            }
            if !Task.isCancelled { busy = false }
    }
}

struct HistoryPage: View {
    @EnvironmentObject private var store:Personal
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var month=Date()
    @State private var selected:String?
    @State private var listening:[String:Double]=[:]
    private let calendar=ReadingHistory.calendar()

    private var today:String { Records.key(Date()) }
    private var currentMonth:Bool { calendar.isDate(month,equalTo:Date(),toGranularity:.month) }
    private var dates:[Date?] { ReadingHistory.month(month,calendar:calendar) }
    private var monthTitle:String {
        let parts=calendar.dateComponents([.year,.month],from:month)
        return "\(parts.year ?? 0)年\(parts.month ?? 0)月"
    }
    private func activity(_ key:String)->ReadingDayActivity {
        ReadingDayActivity(visits:Array((store.records.days[key] ?? [:]).values),legacyListening:listening[key] ?? 0)
    }
    private var monthActivity:[ReadingDayActivity] { dates.compactMap{$0}.map{activity(Records.key($0))} }
    private var summary:ReadingMonthSummary { ReadingMonthSummary(monthActivity) }
    private var checkin:CheckinSummary? {
        guard let key=selected ?? (currentMonth ? today:nil) else { return nil }
        return CheckinSummary.make(date:key,days:store.records.days,listening:listening)
    }
    private var visibleRows:[Visit] {
        if let selected { return activity(selected).visits.sorted{$0.last>$1.last} }
        var merged:[String:Visit]=[:]
        for value in monthActivity.flatMap(\.visits) {
            if var previous=merged[value.id] {
                previous.last=max(previous.last,value.last)
                previous.seconds+=value.seconds
                previous.listenSeconds=(previous.listenSeconds ?? 0)+(value.listenSeconds ?? 0)
                previous.count+=value.count
                merged[value.id]=previous
            } else { merged[value.id]=value }
        }
        return Array(merged.values.sorted{$0.last>$1.last}.prefix(10))
    }
    private func time(_ seconds:Int)->String {
        if seconds < 60 { return "\(seconds) 秒" }
        if seconds < 3600 { return "\(seconds/60) 分钟" }
        return "\(seconds/3600) 小时 \(seconds%3600/60) 分"
    }
    private func shortTime(_ seconds:Int)->String {
        seconds<60 ? "\(seconds) 秒":seconds<3600 ? "\(seconds/60) 分":"\(String(format:"%.1f",Double(seconds)/3600)) 小时"
    }
    private func refreshListening() {
        listening=UserDefaults.standard.dictionaryRepresentation().reduce(into:[String:Double]()){ values,pair in
            if pair.key.hasPrefix("listen."),let seconds=pair.value as? Double { values[String(pair.key.dropFirst(7))]=seconds }
        }
    }
    private func moveMonth(_ offset:Int) {
        guard let next=calendar.date(byAdding:.month,value:offset,to:month),
              let start=calendar.dateInterval(of:.month,for:next)?.start,
              let latest=calendar.dateInterval(of:.month,for:Date())?.start,start<=latest else { return }
        month=start;selected=nil
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                VStack(spacing:16) {
                    HStack {
                        Button { moveMonth(-1) } label:{ Image(systemName:"chevron.left").frame(width:44,height:44) }
                            .accessibilityLabel("上个月")
                        Spacer()
                        Text(monthTitle).font(.headline).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button { moveMonth(1) } label:{ Image(systemName:"chevron.right").frame(width:44,height:44) }
                            .disabled(currentMonth).accessibilityLabel("下个月")
                    }.buttonStyle(.plain)
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:typeSize.isAccessibilitySize ? 2:4),spacing:12) {
                        metric("\(summary.days) 天","阅读天数")
                        metric("\(summary.articles) 篇","文章")
                        metric(shortTime(summary.readSeconds),"阅读")
                        metric(shortTime(summary.listenSeconds),"听读")
                    }
                    Divider()
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:7),spacing:5) {
                        ForEach(["一","二","三","四","五","六","日"],id:\.self) { Text($0).font(.caption).foregroundStyle(Color.detailText).frame(height:24) }
                        ForEach(dates.indices,id:\.self) { index in
                            if let date=dates[index] { dayCell(date) } else { Color.clear.frame(height:42).accessibilityHidden(true) }
                        }
                    }
                    HStack(spacing:12) {
                        Label("阅读",systemImage:"circle.fill").foregroundStyle(.green)
                        Label("听读",systemImage:"circle.fill").foregroundStyle(.blue)
                        Spacer()
                        if selected != nil {
                            Button("回到本月记录") { selected=nil }.font(.caption).foregroundStyle(Color.detailText)
                        }
                    }.font(.caption)
                }.padding(14).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:22))
                if let checkin,checkin.active {
                    NavigationLink { ReadingCheckinPage(summary:checkin) } label:{
                        HStack {
                            VStack(alignment:.leading,spacing:5) {
                                Text(selected == nil ? "今日阅读":"当天阅读").font(.headline)
                                Text("\(checkin.articles) 篇 · 阅读 \(time(checkin.readSeconds)) · 听读 \(time(checkin.listenSeconds))")
                                    .font(.caption).foregroundStyle(Color.detailText)
                            }
                            Spacer(minLength:10)
                            Label("打卡",systemImage:"checkmark.circle").font(.subheadline.weight(.medium))
                                .foregroundStyle(Color.selectedInk).padding(.horizontal,12).padding(.vertical,9)
                                .background(Color.selectionFill,in:Capsule())
                        }.padding(16).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:18))
                    }.buttonStyle(.plain).accessibilityIdentifier("history-checkin")
                }
                Text(selected.map{ $0.replacingOccurrences(of:"-",with:".")+" 阅读与听读" } ?? "最近阅读与听读").font(.title3.bold()).padding(.leading,4)
                if visibleRows.isEmpty {
                    ContentUnavailableView("暂无文章记录",systemImage:"clock",description:Text("仅累计实际阅读或听读的文章。"))
                        .frame(maxWidth:.infinity).padding(.vertical,16)
                } else {
                    VStack(spacing:0) {
                        ForEach(visibleRows) { visit in
                            NavigationLink { OpenEntry(entry:visit.entry,mark:nil,query:"") } label:{
                                VStack(alignment:.leading,spacing:8) {
                                    Text(visit.entry.article.t).font(.body.weight(.medium)).fixedSize(horizontal:false,vertical:true)
                                    Text(([visit.entry.source.name]+(visit.seconds>0 ? ["读 "+time(visit.seconds)]:[])+((visit.listenSeconds ?? 0)>0 ? ["听 "+time(visit.listenSeconds ?? 0)]:[])).joined(separator:" · "))
                                        .font(.caption).foregroundStyle(Color.detailText)
                                }.frame(maxWidth:.infinity,alignment:.leading).padding(15)
                            }.buttonStyle(.plain)
                            if visit.id != visibleRows.last?.id { Divider().padding(.leading,15) }
                        }
                    }.background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:18))
                }
            }.padding(16).frame(maxWidth:650).frame(maxWidth:.infinity)
        }.background(Color.pageBase).navigationTitle("阅读记录")
            .onAppear { refreshListening() }
            .onReceive(Timer.publish(every:10,on:.main,in:.common).autoconnect()) { _ in refreshListening() }
    }
    private func metric(_ value:String,_ title:String)->some View {
        VStack(spacing:4){
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(Color.detailText)
        }.frame(maxWidth:.infinity)
    }
    private func dayCell(_ date:Date)->some View {
        let key=Records.key(date),value=activity(key)
        let future=key>today
        let level=[300,900,1800,3600].filter{value.readSeconds >= $0}.count
        return Button {
            selected=selected==key ? nil:key
        } label:{
            VStack(spacing:2) {
                Text(String(calendar.component(.day,from:date))).font(.callout.weight(key==today ? .semibold:.regular)).monospacedDigit()
                Circle().fill(value.listenSeconds>0 ? Color.blue:Color.clear).frame(width:5,height:5)
            }.frame(maxWidth:.infinity,minHeight:42)
            .background(value.readSeconds>0 ? Color.green.opacity(0.13+Double(level)*0.12):Color.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:10))
            .overlay { RoundedRectangle(cornerRadius:10).stroke(selected==key ? Color.readerAccent:key==today ? Color.detailText.opacity(0.6):Color.clear,lineWidth:1.5) }
        }.buttonStyle(.plain).disabled(future)
            .opacity(future ? 0.35:1)
            .accessibilityLabel(key+"，阅读 "+time(value.readSeconds)+"，听读 "+time(value.listenSeconds))
            .accessibilityAddTraits(selected==key ? .isSelected:[])
    }
}

struct SettingsPage: View {
    @AppStorage("lastBackup") private var backup = 0.0
    private var version:String { Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "" }
    @AppStorage("collapseIssues") private var continuous = false
    @AppStorage("sources") private var reminderSources = allSources
    @ObservedObject private var issueReminders = NewIssueReminder.shared
    @EnvironmentObject private var sourceRegistry:PublicationDatesStore
    @AppStorage("showReadingProgress") private var showProgress = false
    @AppStorage("showPublicationDate") private var showDate = false
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("font") private var font = ""
    @AppStorage("voiceID") private var voiceID = ""
    @AppStorage("paper") private var paper = 4
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: Personal
    var body: some View {
        Form {
            Section("阅读体验") {
                NavigationLink {
                    ScrollView {
                        VStack(spacing:16) {
                            TypographyPreview()
                            ReadingControls()
                        }.padding().frame(maxWidth:600)
                    }.background(ReaderPaperSurface(paper:paper,scheme:scheme)).navigationTitle("阅读设置").navigationBarTitleDisplayMode(.inline)
                } label: { LabeledContent { Text(ReaderFont.all.first { $0.id == font }?.name ?? "系统默认") } label: { Label("字体与排版",systemImage:"textformat.size") } }
                NavigationLink { VoicePanel() } label: {
                    HStack {
                        Label("朗读设置",systemImage:"waveform")
                        Spacer()
                        Text(Voices.selected(voiceID)).lineLimit(1).foregroundStyle(Color.detailText)
                    }
                }
                Picker(selection:$appearance) {
                    Text("跟随系统").tag(0)
                    Text("浅色").tag(1)
                    Text("深色").tag(2)
                } label: { Label("外观",systemImage:"circle.lefthalf.filled") }
            }
            Section("书架与目录") {
                NavigationLink { SourcesPage() } label: {
                    LabeledContent { Text("\(Publication.allCases.filter { enabled(reminderSources,$0) }.count) 个") } label: { Label("阅读源",systemImage:"books.vertical") }
                }
                Toggle(isOn:$continuous) { Label("目录自动展开",systemImage:"list.bullet.below.rectangle") }
                Toggle(isOn:$showProgress) { Label("显示阅读进度",systemImage:"bookmark") }
                Toggle(isOn:$showDate) { Label("显示发布日期",systemImage:"calendar") }
            }
            Section("通知") {
                NavigationLink { NewIssueReminderPage() } label: {
                    LabeledContent { Text(issueReminders.summary(in:reminderSources)) } label: { Label("新刊提醒",systemImage:"bell") }
                }
            }
            Section("本机数据") {
                NavigationLink { OfflinePage() } label: {
                    Label("下载与存储",systemImage:"arrow.down.circle")
                        .badge(store.downloads.count)
                }
                NavigationLink { BackupPage() } label: {
                    LabeledContent {
                        if backup > 0 { Text(Date(timeIntervalSince1970:backup),style:.date) }
                        else { Text("尚未导出") }
                    } label: { Label("备份与恢复",systemImage:"externaldrive") }
                }
            }
            Section {
                NavigationLink {
                    List {
                        Section("知更助手 · " + version) { Text("个人阅读器，支持本机笔记、离线阅读与系统朗读。") }
                        Section("内容来源") {
                            Link("求是 · 求是网",destination:URL(string:"https://www.qstheory.cn/qs/mulu.htm")!)
                            Link("红旗文稿 · 求是网",destination:URL(string:"https://www.qstheory.cn/hqwglist/mulu.htm")!)
                            Link("党建研究 · 共产党员网",destination:URL(string:"https://djyj.12371.cn/01")!)
                            Link("学习时报",destination:URL(string:"https://paper.studytimes.cn/")!)
                            Link("政策 · 政策网",destination:URL(string:"https://www.policy.net.cn/qknf/index.html")!)
                        }
                NavigationLink { List(ReaderFont.all,id:\.name) { face in
                    NavigationLink(face.name) {
                        ScrollView { Text(face.license).font(.footnote).textSelection(.enabled).padding() }
                    }
                }.navigationTitle("字体许可") } label: { Label("字体许可",systemImage:"doc.text") }
                        Section("版权说明") { Text("文章与图片版权归原作者及出版机构所有。") }
                    }.navigationTitle("关于")
                } label: { Label("关于知更助手",systemImage:"info.circle") }
            } footer: { Text("收藏、笔记和记录仅保存在本机。删除应用前请注意保留数据。") }
        }.labelStyle(SettingsLabel()).navigationTitle("设置")
         .task(id:sourceRegistry.current?.version) { await issueReminders.refreshAuthorization() }
    }
}

private struct SettingsLabel: LabelStyle {
    func makeBody(configuration:Configuration) -> some View {
        HStack(spacing:12) {
            configuration.icon.font(.system(size:16,weight:.medium))
                .foregroundStyle(Color.selectedInk).frame(width:32,height:32)
                .background(Color.selectionFill,in:RoundedRectangle(cornerRadius:9))
            configuration.title
        }
    }
}

struct ReaderFont {
    let name: String
    let id: String
    let file: String
    var license: String {
        guard let path = Bundle.main.url(forResource: file, withExtension: "txt") else { return "" }
        return (try? String(contentsOf: path, encoding: .utf8)) ?? ""
    }
    static let all = [
        ReaderFont(name:"思源黑体",id:"ZhigengSans-Regular",file:"sans-OFL"),
        ReaderFont(name:"寒蝉全圆体",id:"ZhigengRound-Regular",file:"round-OFL"),
        ReaderFont(name:"思源宋体",id:"ZhigengSerif-Regular",file:"serif-OFL"),
        ReaderFont(name:"霞鹜文楷",id:"ZhigengKai-Regular",file:"kai-OFL")
    ]
}

struct ReadingStats {
    var favorite = "暂无"
    var streak = 0
    var longest = 0
    var listened = 0
    init(days:[String:[String:Visit]],dates:[Date]) {
        var counts = [String:Int]()
        var current = 0
        for date in dates {
            let key = Records.key(date)
            listened += Int(UserDefaults.standard.double(forKey:"listen."+key))
            guard let day = days[key] else { current = 0; continue }
            current += 1
            streak = max(current,streak)
            longest = max(longest,day.values.reduce(0) { $0+$1.seconds })
            for visit in day.values { counts[visit.entry.source.name,default:0] += visit.count }
        }
        favorite = counts.max { $0.value < $1.value }?.key ?? "暂无"
    }
}
