import SwiftUI

struct IssueArt:View {
    let issue:Issue
    static func artwork(_ issue:Issue) -> UIImage? {
        let root = ReadingCache.starter
        let url = root.appending(path:issue.id+".latest")
        if FileManager.default.fileExists(atPath:url.path),
           let cover = UIImage(contentsOfFile:root.appending(path:issue.source.id+".jpg").path) { return cover }
        let size = CGSize(width:420,height:580)
        return UIGraphicsImageRenderer(size:size).image { context in
            Palette.rgb(0xf9f2e5).setFill()
            context.fill(CGRect(origin:.zero,size:size))
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            func draw(_ text:String,_ y:CGFloat,_ font:UIFont,_ color:UIColor) {
                (text as NSString).draw(in:CGRect(x:8,y:y,width:404,height:110),withAttributes:[.paragraphStyle:style,.font:font,.foregroundColor:color])
            }
            draw(issue.source.name,142,UIFont(name:"ZhigengKai-Regular",size:86) ?? .systemFont(ofSize:76,weight:.bold),Palette.rgb(0xb52430))
            Palette.rgb(0xb52430).setFill()
            context.fill(CGRect(x:176,y:298,width:68,height:4))
            draw(issue.label,350,.systemFont(ofSize:29,weight:.medium),Palette.rgb(0x544439))
        }
    }
    @State private var image:UIImage?
    var body:some View {
        Group {
            if let image { Image(uiImage:image).resizable().scaledToFit().shadow(color:.black.opacity(0.17),radius:6,y:4) }
            else { Color.clear }
        }.task(id:issue.id) { image = Self.artwork(issue) }.accessibilityLabel(issue.source.name+issue.label)
    }
}

struct MiniPlayer: View {
    @EnvironmentObject private var player:Player
    var body:some View {
        HStack(spacing:2) {
            Button { player.presented = true } label: {
                HStack {
                    if let issue=player.issue { IssueArt(issue:issue).frame(width:28,height:36) } else { Image(systemName:"waveform").foregroundStyle(Color.readerAccent) }
                    VStack(alignment:.leading,spacing:5) {
                        Text(player.current?.t ?? "").font(.subheadline.weight(.medium)).lineLimit(1)
                        ProgressView(value:player.fraction)
                    }
                }.frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
            }
            Button { player.toggle() } label: { Image(systemName:player.paused ? "play.fill":"pause.fill").frame(width:44,height:44) }.accessibilityLabel(player.paused ? "继续":"暂停")
            Button { player.stop() } label: { Image(systemName:"stop.fill").font(.system(size:14)).frame(width:32,height:32).background(.quaternary,in:Circle()).frame(width:44,height:44) }.accessibilityLabel("结束朗读")
        }.buttonStyle(.plain).padding(.leading,16).padding(.trailing,5)
    }
}

struct PlayerPage:View {
    var embedded=false
    @EnvironmentObject private var player:Player
    @State private var seeking:Double?
    @State private var showSettings=false
    @State private var showVoices=false
    @State private var detached=false
    @State private var returnToken=UUID()
    @AppStorage("speed") private var speed=1.0
    @AppStorage("paper") private var playerPaper=4
    @AppStorage("font") private var readerFace=""
    @Environment(\.colorScheme) private var applicationScheme
    private var playerScheme:ColorScheme { ReaderPaperDesign.active(playerPaper,systemDark:applicationScheme == .dark).dark ? .dark:.light }
    private var ratio:Double { seeking ?? player.fraction }
    private var ink:Color { Color.readingInk(playerPaper,applicationScheme) }
    private var muted:Color { Color.readingDetail(playerPaper,applicationScheme) }
    private var accent:Color { Color.readingAccent(playerPaper,applicationScheme) }
    var body: some View {
        GeometryReader { geo in
            let panelHeight = embedded ? min(geo.size.height,640) : geo.size.height
            VStack(spacing:12) {
                Button { player.presented=false } label: {
                    Capsule().fill(muted.opacity(0.48)).frame(width:36,height:5)
                        .frame(maxWidth:.infinity,minHeight:22).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("收起播放器")
                HStack(spacing:14) {
                    if let issue=player.issue { IssueArt(issue:issue).frame(width:48,height:66) }
                    VStack(alignment:.leading,spacing:7) {
                        Text(player.current?.t ?? "").font(.headline).lineLimit(3).multilineTextAlignment(.leading)
                        if let issue=player.issue { Text(issue.source.name+" · "+issue.label).font(.subheadline).foregroundStyle(muted).lineLimit(1) }
                    }
                    Spacer(minLength:0)
                }
                transcript.frame(maxHeight:.infinity)
                timeline
                HStack(spacing:34) {
                    Button { player.skip(seconds:-15) } label: { Image(systemName:"gobackward.15").font(.system(size:30,weight:.regular)).frame(width:52,height:54) }.accessibilityLabel("后退约15秒")
                    Button { player.toggle() } label: { Image(systemName:player.paused ? "play.fill":"pause.fill").font(.system(size:30,weight:.medium)).frame(width:64,height:64).background(.thinMaterial,in:Circle()) }.accessibilityLabel(player.paused ? "继续朗读":"暂停朗读")
                    Button { player.skip(seconds:15) } label: { Image(systemName:"goforward.15").font(.system(size:30,weight:.regular)).frame(width:52,height:54) }.accessibilityLabel("前进约15秒")
                }.buttonStyle(.plain).foregroundStyle(ink)
                options
            }.padding(16).frame(maxWidth:620).frame(height:panelHeight)
             .background { RoundedRectangle(cornerRadius:30).fill(.regularMaterial).overlay { RoundedRectangle(cornerRadius:30).fill(Color.paper(playerPaper,applicationScheme).opacity(0.64)) } }
             .overlay { RoundedRectangle(cornerRadius:30).strokeBorder(ink.opacity(0.12),lineWidth:1).allowsHitTesting(false) }
             .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottom)
        }.padding(embedded ? 0:12)
        .background { if !embedded { ReaderPaperSurface(paper:playerPaper,scheme:applicationScheme).ignoresSafeArea() } }
        .foregroundStyle(ink).environment(\.colorScheme,playerScheme)
        .sheet(isPresented:$player.queueShown) { QueuePage() }
        .sheet(isPresented:$showSettings) { NavigationStack { VoicePanel().toolbar { ClosePanel { showSettings=false } } }.presentationDetents([.medium,.large]) }
        .sheet(isPresented:$showVoices) { NavigationStack { VoicePanel(voicesOnly:true).toolbar { ClosePanel { showVoices=false } } }.presentationDetents([.medium,.large]) }
    }
    private var transcript:some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:16) {
                    ForEach(player.contextLines) { line in
                        Button { detached=false; player.seekLine(line) } label: {
                            Text(line.text)
                                .font(readerFace.isEmpty ? .system(size:21,weight:line.active ? .semibold:.regular) : .custom(readerFace,size:21).weight(line.active ? .semibold:.regular))
                                .lineSpacing(7)
                                .foregroundStyle(line.active ? ink:muted.opacity(0.70))
                                .frame(maxWidth:.infinity,alignment:.leading).multilineTextAlignment(.leading)
                        }.buttonStyle(.plain).id(line.id).accessibilityAddTraits(line.active ? .isSelected:[])
                    }
                }.padding(.vertical,16).padding(.horizontal,5)
            }.scrollIndicators(.hidden)
             .simultaneousGesture(DragGesture(minimumDistance:15).onChanged { _ in if !detached { detached=true } })
             .onChange(of:player.contextLines.first(where:\.active)?.id,initial:true) { _,id in
                if !detached,let id { withAnimation(.easeInOut(duration:0.24)) { proxy.scrollTo(id,anchor:.center) } }
             }
             .onChange(of:returnToken) { _,_ in if let id=player.contextLines.first(where:\.active)?.id { withAnimation { proxy.scrollTo(id,anchor:.center) } } }
             .overlay(alignment:.bottomTrailing) {
                 if detached {
                     Button { detached=false; returnToken=UUID() } label: { Label("当前朗读",systemImage:"location.fill").font(.caption.weight(.medium)).padding(9).floatingSurface(Capsule()) }
                 }
             }
        }
    }
    private func formatted(_ value:Double)->String {
        let secs=max(0,Int(value.isFinite ? value:0))
        return String(format:"%d:%02d",secs/60,secs%60)
    }
    private var timeline:some View {
        VStack(spacing:0) {
            Slider(value:Binding(get:{ ratio },set:{ seeking=$0 }),in:0...1,onEditingChanged:{ dragging in
                if !dragging, let seeking { player.seek(seeking); self.seeking=nil }
            }).tint(accent).accessibilityLabel("朗读进度")
            HStack {
                Text(formatted(ratio*player.duration))
                Spacer()
                Text("约剩 "+formatted((1-ratio)*player.duration))
            }.font(.caption.monospacedDigit()).foregroundStyle(muted)
        }.onChange(of:player.current?.u) { _,_ in seeking=nil; detached=false }
    }
    private var options:some View {
        HStack(spacing:0) {
            Menu {
                ForEach([0.75,0.9,1.0,1.1,1.25,1.5,1.75,2.0],id:\.self) { value in
                    Button { speed=value; player.changeSpeed(value) } label: {
                        if speed == value { Label(String(format:"%g×",value),systemImage:"checkmark") }
                        else { Text(String(format:"%g×",value)) }
                    }
                }
            } label: { Text(String(format:"%g×",speed)).font(.subheadline.weight(.medium)).frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle()) }
            Button { showVoices=true } label:{ symbol("waveform","音色") }
            Menu {
                Button("关闭定时") { player.schedule(0) }
                Button("本篇结束") { player.schedule(-1) }
                ForEach([10,20,30,60],id:\.self) { n in Button("\(n) 分钟") { player.schedule(n) } }
            } label: { symbol("timer","定时关闭") }
            Button { player.queueShown=true } label: { symbol("list.bullet","播放队列") }
            Button { showSettings=true } label:{ symbol("gearshape","朗读设置") }
        }.buttonStyle(.plain).foregroundStyle(ink).padding(3).floatingSurface(Capsule())
    }
    private func symbol(_ name:String,_ title:String)->some View {
        Image(systemName:name).font(.system(size:20,weight:.regular)).frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle()).accessibilityLabel(title)
    }
}

struct QueuePage:View {
    @EnvironmentObject private var player:Player
    var body:some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    if !player.upcoming.isEmpty {
                        Section("接下来播放") {
                            ForEach(player.upcoming) { pending in
                                Button(pending.entry.article.t) {
                                    player.nextTrack(pending.id)
                                    player.queueShown = false
                                }.swipeActions {
                                    Button("移除",role:.destructive) { player.removePending(pending.id) }
                                }
                            }
                        }
                    }
                    Section("本期目录") {
                    ForEach(player.articles.indices,id:\.self) { i in
                    Button { player.select(i); player.queueShown = false } label: {
                        HStack {
                            if player.index == i { Image(systemName:"waveform") }
                            else { Text(String(i+1)).font(.caption.monospacedDigit()).frame(width:24) }
                            Text(player.articles[i].t).multilineTextAlignment(.leading)
                        }.foregroundStyle(player.index == i ? Color.selectedInk:Color.pageText).padding(.vertical,5)
                    }.id(i)
                    }
                    }
                }.listStyle(.plain).task { if player.upcoming.isEmpty { await Task.yield(); proxy.scrollTo(player.index,anchor:.center) } }
            }.navigationTitle("本期队列 · \(player.articles.count) 篇").navigationBarTitleDisplayMode(.inline)
            .toolbar { ClosePanel { player.queueShown = false } }
        }.presentationDetents([.medium,.large])
    }
}
