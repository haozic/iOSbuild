import SwiftUI

struct Reader: View {
    let issue: Issue
    let edition: Edition
    let articles: [Article]
    @State var index: Int
    var initialMark: Mark? = nil
    var query = ""
    @EnvironmentObject private var store: Personal
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var voice:Player
    @AppStorage("followVoice") private var follow = true
    @State private var detached = false
    @State private var dismissedSearch = false
    @State private var matches:[(Int,NSRange)] = []
    @State private var focusID = UUID()
    @State private var focusTarget:Int?
    @State private var restoreOffset:CGFloat = 0
    private final class ScrollSample {
        var offset:CGFloat = 0
        var progress = 0
        var position:Int?
        var lastTouch = Date()
        var userScrolling=false
        var accumulate:CGFloat=0
    }
    @State private var sample = ScrollSample()
    @State private var dragStarted = false
    @State private var restoreReady = false
    private var hit:(Int,NSRange)? { !dismissedSearch && matches.indices.contains(match) ? matches[match] : nil }
    private var listening:Bool { voice.current?.u == article.u }
    init(issue: Issue, edition: Edition, articles: [Article], index: Int, initialMark: Mark? = nil, query: String = "") {
        self.issue = issue
        self.edition = edition
        self.articles = articles
        self._index = State(initialValue:index)
        self.initialMark = initialMark
        self.query = query
    }
    @State private var blocks: [Paragraph] = []
    @State private var importedRanges: [UUID:[Mark]] = [:]
    @State private var editing: Mark?
    @State private var hidden = false
    @State private var photo: URL?
    @State private var settings = false
    @State private var panelHeight:CGFloat = 340
    @AppStorage("paragraphGap") private var gap = 1
    @AppStorage("hideOnScroll") private var hideOnScroll = true
    @AppStorage("keepAwake") private var keepAwake = false
    private var paragraphSpace:CGFloat { size * (gap == 0 ? 0.35 : gap == 2 ? 1 : 0.65) }
    private var ink:Color { Color.readingInk(paper,scheme) }
    private var mutedInk:Color { Color.readingDetail(paper,scheme) }
    private var readerScheme:ColorScheme { ReaderPaperDesign.active(paper,systemDark:scheme == .dark).dark ? .dark:.light }
    @State private var contents = false
    @State private var speech = false
    @Environment(\.colorScheme) private var scheme
    @AppStorage("paper") private var paper = 4
    @AppStorage("margin") private var margin = 22
    @AppStorage("indent") private var indent = true
    private var sheetColor:Color { Color.paper(paper,scheme) }
    private var notes:[Mark] {
        store.records.notes.filter { $0.entry.id == entry.id }.sorted { ($0.paragraph,$0.offset) < ($1.paragraph,$1.offset) }
    }
    @State private var tagging = false
    @State private var exportRequest: ArticleExportRequest?
    @State private var displayProgress = 0
    @State private var viewportHeight: CGFloat = 0
    @ScaledMetric(relativeTo:.body) private var dynamicScale:CGFloat = 1
    @AppStorage("readerDynamicType") private var readerDynamicType = true
    @State private var since: Date?
    @State private var tracking: Entry?

    @State private var match = 0
    @AppStorage("font") private var face = ""
    @AppStorage("size") private var preferredSize = 19.0
    private var size:CGFloat { CGFloat(ReaderPaperDesign.textSize(base:preferredSize,scale:Double(dynamicScale),followsSystem:readerDynamicType)) }
    @State private var wordCount = 0
    private var readerTitleFont:Font { face.isEmpty ? .system(size:size * 25/19,weight:.bold) : .custom(face,fixedSize:size * 25/19).weight(.semibold) }
    @AppStorage("spacing") private var spacing = 0.42
    private var article: Article { articles[index] }
    private var entry: Entry { Entry(source:issue.source,article:article) }
    private var favorite: Bool { store.records.favorites.contains { $0.id == entry.id } }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    if let intro = article.intro,!intro.isEmpty {
                        Text(intro).font(.system(size:size*0.84)).foregroundStyle(mutedInk).multilineTextAlignment(.center).frame(maxWidth:.infinity).padding(.top,18)
                    }
                    Text(article.t).font(readerTitleFont).foregroundStyle(ink).lineSpacing(6).multilineTextAlignment(.leading)
                        .frame(maxWidth:.infinity,alignment:.leading).padding(.top,18).id(-1)
                        .onGeometryChange(for:Bool.self) { $0.frame(in:.named("readerViewport")).maxY > 0 } action:{ visible in
                            if visible { sample.position = -1; sample.offset = 0 }
                        }
                    if let subtitle = article.subtitle,!subtitle.isEmpty {
                        Text(subtitle).font(.system(size:size*0.95,weight:.medium)).foregroundStyle(ink).multilineTextAlignment(.center).frame(maxWidth:.infinity).padding(.top,8)
                    }
                    if !article.author.isEmpty {
                        Text(article.author).font(.system(size:size*0.84)).foregroundStyle(ink)
                            .multilineTextAlignment(.center).frame(maxWidth:.infinity).padding(.top,14)
                    }
                    Text(([issue.source.name,issue.label] + (wordCount > 0 ? ["约 \(wordCount) 字","约 \(max(1,Int(ceil(Double(wordCount)/400)))) 分钟"] : [])).joined(separator:" · "))
                        .font(.system(size:size*0.74)).foregroundStyle(mutedInk)
                        .multilineTextAlignment(.leading).frame(maxWidth:.infinity,alignment:.leading).padding(.top,10).padding(.bottom,18)
                    ForEach(blocks.indices,id:\.self) { i in
                        let block = blocks[i]
                        paragraph(i, block).padding(.top,block.caption ? 6 : paragraphSpace).id(i)
                            .onGeometryChange(for:CGFloat.self) { geo in
                                let rect = geo.frame(in:.named("readerViewport"))
                                return rect.minY <= 0 && rect.maxY > 0 ? -rect.minY : -1
                            } action: { distance in
                                if distance >= 0 { sample.offset = distance; sample.position = i }
                            }

                    }
                }
                .scrollTargetLayout()
                .frame(maxWidth:680).padding(.horizontal,CGFloat(margin)).padding(.bottom,120).frame(maxWidth:.infinity)
                .background { Color.clear.contentShape(Rectangle()).onTapGesture { toggleChrome() } }
                .onGeometryChange(for:Int.self) { geometry in
                    let frame = geometry.frame(in:.named("readerViewport"))
                    guard viewportHeight > 0 else { return 0 }
                    return Records.percent(offset:Double(-frame.minY),height:Double(max(0,frame.height-120)),viewport:Double(viewportHeight))
                } action: { value in sample.progress = value; let step = value / 5 * 5; if displayProgress != step { displayProgress = step }; if value == 0 && !dragStarted { sample.position = -1; sample.offset = 0 } }
            }
            .readerInteraction(phase:{ interacting in
                sample.userScrolling=interacting
                sample.accumulate=0
                if interacting {
                    sample.lastTouch=Date()
                    if !dragStarted { dragStarted=true }
                    if !restoreReady { restoreReady=true }
                    if focusTarget != nil { focusTarget=nil }
                    if listening && !voice.presented && !detached { detached=true }
                }
            }, delta:{ delta in
                guard sample.userScrolling else { return }
                if Date().timeIntervalSince(sample.lastTouch) > 1 { sample.lastTouch=Date() }
                if sample.accumulate*delta < 0 { sample.accumulate=0 }
                sample.accumulate+=delta
                guard hideOnScroll && hit == nil && !(voice.presented && listening) else { return }
                if sample.accumulate > 42 && !hidden { hidden=true; sample.accumulate=0 }
                else if sample.accumulate < -30 && hidden { hidden=false; sample.accumulate=0 }
            })
            .coordinateSpace(name:"readerViewport")
            .onGeometryChange(for:CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }

            .id(article.u)
            .background(ReaderPaperSurface(paper:paper,scheme:scheme).ignoresSafeArea())
            .overlay(alignment:.bottomTrailing) {
                if !hidden && displayProgress > 4 && (sample.position ?? -1) >= 0 {
                    Button { withAnimation { proxy.scrollTo(-1,anchor:.top) } } label: {
                        Image(systemName:"arrow.up").font(.body.bold()).frame(width:44,height:44)
                            .foregroundStyle(Color.pageText).floatingSurface(Circle())
                            .overlay { Circle().trim(from:0,to:CGFloat(displayProgress)/100).stroke(Color.readerAccent,lineWidth:2).rotationEffect(.degrees(-90)) }
                    }.accessibilityLabel("返回顶部").padding().padding(.bottom,hit != nil ? 110 : 64)
                }
            }
            .overlay(alignment:.bottom) {
                ZStack(alignment:.bottom) {
                    if voice.readerVisible && voice.presented && listening { PlayerPage(embedded:true).padding(.horizontal,10).padding(.bottom,78) }
                    if !hidden || (voice.presented && listening) { bottomBar(proxy) }
                }
            }
            .sheet(isPresented:$contents) {
                ArticlePanel(issue:issue,articles:articles,index:index,notes:notes,select:{ i in
                    contents = false
                    move(i)
                },jump:{ mark in
                    contents = false
                    proxy.scrollTo(importedRanges[mark.id]?.first?.paragraph ?? mark.paragraph,anchor:.center)
                }).presentationBackground { ZStack { Rectangle().fill(.regularMaterial); sheetColor.opacity(0.82) } }
            }
            .onChange(of:voice.returnToText) { _,_ in
                detached = false
                guard voice.issue?.id == issue.id else { return }
                follow = true
                if listening { dismissedSearch = true; locate(voice.paragraph,proxy) }
                else if let i = articles.firstIndex(where:{ $0.u == voice.current?.u }) { move(i) }
            }
            .onChange(of:voice.sentence) { _,_ in
                if follow && listening && !detached { focusTarget = voice.paragraph; focusID = UUID() }
            }
            .onChange(of:voice.paragraph) { _,value in
                if follow && !detached && listening && value >= 0 { withAnimation { proxy.scrollTo(value,anchor:.center) } }
            }
            .onChange(of:voice.current?.u) { old,next in
                if follow && !detached && old == article.u, let i = articles.firstIndex(where: { $0.u == next }) { move(i) }
            }
            .task(id:article.u) { await openArticle(proxy) }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden,for:.tabBar)
        .toolbar(hidden ? .hidden : .visible,for:.navigationBar)
        .toolbarBackground(sheetColor,for:.navigationBar)
        .toolbarColorScheme(readerScheme,for:.navigationBar)
        .fullScreenCover(isPresented:Binding(get:{photo != nil},set:{ if !$0 { photo = nil } })) {
            if let photo { ImagePreview(url:photo) }
        }
        .sheet(item:$editing) { NoteEditor(mark:$0) }
        .sheet(isPresented:$tagging) { TagEditor(entry:entry) }
        .sheet(item:$exportRequest) { ArticleExportView(request:$0) }
        .sheet(isPresented:$speech) {
            NavigationStack { VoicePanel().toolbar { ClosePanel { speech = false } } }
        }
        .sheet(isPresented:$settings) {
            ScrollView {
                ReadingControls(close:{ settings = false },appScheme:scheme)
                    .padding(.horizontal,22).padding(.top,16).padding(.bottom,6)
                    .onGeometryChange(for:CGFloat.self) { $0.size.height } action: { panelHeight = ceil($0) }
            }.scrollBounceBehavior(.basedOnSize)
                .presentationBackground { ZStack { Rectangle().fill(.regularMaterial); sheetColor.opacity(0.78) } }
                .presentationDetents([.height(panelHeight),.large]).presentationDragIndicator(.visible)
        }
        .environment(\.colorScheme,readerScheme)
.sensoryFeedback(.selection,trigger:favorite)
        .onChange(of:keepAwake) { _,value in UIApplication.shared.isIdleTimerDisabled = value && phase == .active }
        .onChange(of:phase) { _,next in
            UIApplication.shared.isIdleTimerDisabled = keepAwake && next == .active
            if next == .active { since = Date() }
            else { flush(); since = nil }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = keepAwake && phase == .active; voice.readerVisible = true; voice.readerIssue = issue.id; follow = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; flush(); since = nil; voice.readerVisible = false; voice.readerIssue = nil }
    }

    private func toggleChrome() {
        guard editing == nil else { return }
        hidden.toggle()
    }

    private func bottomBar(_ proxy: ScrollViewProxy) -> some View {
        VStack(spacing:0) {
            if hit != nil {
                HStack {
                    Button { find(-1,proxy) } label: { Image(systemName:"chevron.up").frame(width:44,height:44) }.accessibilityLabel("上一处")
                    Text("\(match+1) / \(matches.count)").monospacedDigit()
                    Button { find(1,proxy) } label: { Image(systemName:"chevron.down").frame(width:44,height:44) }.accessibilityLabel("下一处")
                    Spacer()
                    ClosePanel { dismissedSearch = true; focusTarget = nil }
                }.font(.subheadline).padding(.horizontal)
            }
            if listening && detached {
                Button { detached=false; follow=true; locate(voice.paragraph,proxy) } label: {
                    Label("返回朗读位置",systemImage:"scope").font(.caption.weight(.medium))
                        .frame(maxWidth:.infinity,minHeight:36)
                }.buttonStyle(.plain).foregroundStyle(Color.selectedInk)
            }
            controls
        }.frame(maxWidth:560).padding(.horizontal,14).padding(.bottom,4)
    }

    private func locate(_ i:Int,_ proxy:ScrollViewProxy) {
        restoreOffset = 0
        focusTarget = i
        focusID = UUID()
        proxy.scrollTo(i,anchor:.center)
    }
    private func find(_ delta:Int,_ proxy:ScrollViewProxy) {
        guard !matches.isEmpty else { return }
        match = (match+matches.count+delta)%matches.count
        detached = true
        locate(matches[match].0,proxy)
    }
    private func openArticle(_ proxy: ScrollViewProxy) async {
        restoreReady = false
        let current = entry
        let raw = edition.bodies[current.article.u] ?? ""
        let parsed = await Task.detached { Paragraph.parse(raw,article:current.article) }.value
        guard !Task.isCancelled else { return }
        blocks = parsed
        wordCount = parsed.filter { $0.image == nil && !$0.caption }.reduce(0) { $0 + $1.text.filter { !$0.isWhitespace && $0 != "*" }.count }
        importedRanges = [:]
        for mark in store.records.notes where mark.entry.id == current.id && mark.parts != nil {
            importedRanges[mark.id] = mark.displayed(in:parsed)
        }
        let term = query
        matches = parsed.indices.flatMap { i in
            TextMap.hits(parsed[i].text.replacingOccurrences(of:"**",with:""),term).map { (i,$0) }
        }
        tracking = current
        since = Date()
        sample.lastTouch = Date()
        store.change { $0.visit(current, at: Date()) }
        var target = store.records.positions[current.id] ?? -1
        if target < 0, let percent = store.records.progress?[current.id], percent > 0, !parsed.isEmpty {
            target = min(parsed.count-1, parsed.count*percent/100)
        }
        if let note = initialMark, note.entry.id == current.id {
            target = importedRanges[note.id]?.first?.paragraph ?? parsed.indices.first(where: { i in
                i == note.paragraph && parsed[i].visibleRange(note,in:parsed[i].text.replacingOccurrences(of:"**",with:"")) != nil
            }) ?? parsed.firstIndex(where: { $0.text.contains(note.quote) }) ?? target
        } else if let hit = parsed.firstIndex(where: { !query.isEmpty && $0.text.replacingOccurrences(of:"**",with:"").localizedStandardContains(query) }) { target = hit }
        if follow && listening && query.isEmpty && initialMark == nil { target = voice.paragraph }
        dragStarted = false
        let restoring = initialMark == nil && hit == nil && !(follow && listening)
        restoreOffset = restoring ? CGFloat(store.records.offsets?[current.id] ?? 0) : 0
        if !parsed.indices.contains(target) { target = -1 }
        for delay in [0,180,480] {
            do { try await Task.sleep(for:.milliseconds(delay)) } catch { return }
            if dragStarted || Task.isCancelled { break }
            focusTarget = target
            focusID = UUID()
            proxy.scrollTo(target,anchor:restoring ? .top:.center)
        }
        restoreReady = true
        while !Task.isCancelled {
            do { try await Task.sleep(for:.seconds(30)) } catch { break }
            flush()
        }
    }

    @ViewBuilder private func paragraph(_ i: Int, _ block: Paragraph) -> some View {
        if i == 0 && block.text.replacingOccurrences(of:"**",with:"") == article.t + "※" {
            Color.clear.frame(height:0)
        } else if let url = block.image {
            AsyncImage(url:url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFit().onTapGesture { photo = url }
                case .failure: Label("图片暂不可用",systemImage:"photo").foregroundStyle(.secondary)
                default: ProgressView()
                }
            }.frame(maxWidth:.infinity)
        } else {
            let notes = self.notes.compactMap { mark -> Mark? in
                guard let ranges = importedRanges[mark.id] else { return mark.paragraph == i ? mark : nil }
                guard var segment = ranges.first(where:{ $0.paragraph == i }) else { return nil }
                segment.color = mark.color
                segment.note = mark.note
                segment.unlined = mark.unlined
                return segment
            }
            Selectable(block:block,entry:entry,number:i,marks:notes,face:face,size:size,spacing:spacing,hit:dismissedSearch ? "" : query,
                       activeRange:hit?.0 == i ? hit?.1:nil,
                       speaking:listening && voice.paragraph == i ? voice.sentence:nil,
                       focus:focusTarget == i ? focusID:nil,inset:restoreOffset,indent:indent,tap:toggleChrome,listen:{ play(i) },
                       edit:{ selected in editing = store.records.notes.first(where:{ $0.id == selected.id }) ?? selected }, save:{ mark in store.change { $0.update(mark) } })
                .background(listening && voice.paragraph == i ? Color.selectionFill : .clear,in:RoundedRectangle(cornerRadius:6))
        }
    }

    private func bookmark() {
        let current = entry
        if favorite {
            store.change { $0.trashFavorite(current) }
        } else { _ = store.change { $0.addFavorite(current) } }
    }
    private func showVoice() { speech = true }
    private var controls: some View {
        HStack(spacing:10) {
            HStack(spacing:0) {
                tool("朗读","speaker.wave.2",selected:listening && voice.presented) {
                    if listening { voice.presented.toggle() } else { play(); voice.presented = true }
                }.disabled(blocks.isEmpty)
                tool("目录","list.bullet",selected:contents) { contents = true }
                tool("排版","textformat.size",selected:settings) { settings = true }
                Menu {
                    if let url = URL(string:article.u) { Link(destination:url) { Label("原文",systemImage:"arrow.up.right.square") } }
                    Button(favorite ? "取消收藏":"收藏",systemImage:favorite ? "bookmark.fill":"bookmark") { bookmark() }
                    if let url = URL(string:article.u) { ShareLink(item:url,subject:Text(article.t)) { Label("分享",systemImage:"square.and.arrow.up") } }
                    Button("导出",systemImage:"square.and.arrow.down") {
                        if let body = edition.bodies[article.u], !body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                            exportRequest = ArticleExportRequest(issue:issue,article:article,body:body,notes:notes)
                        }
                    }.disabled((edition.bodies[article.u] ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                    if favorite { Button("编辑标签",systemImage:"tag") { tagging = true } }
                    Button("上一篇",systemImage:"chevron.left") { move(index-1) }.disabled(index == 0)
                } label: { toolLabel("更多","ellipsis",selected:false) }
            }.padding(4).floatingSurface(Capsule())
            Button {
                if index+1 == articles.count { contents = true } else { move(index+1) }
            } label: {
                VStack(spacing:3) {
                    Image(systemName:index+1 == articles.count ? "checkmark":"chevron.right").font(.system(size:20,weight:.medium))
                    Text(index+1 == articles.count ? "本期完":"下一篇").font(.caption2).lineLimit(1)
                }.frame(width:62,height:62).foregroundStyle(ink).floatingSurface(Circle())
            }.buttonStyle(.plain)
        }
    }
    private func toolLabel(_ title:String,_ icon:String,selected:Bool) -> some View {
        VStack(spacing:4) {
            Image(systemName:icon).font(.system(size:20,weight:.regular)).frame(height:23)
            Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth:.infinity,minHeight:54).contentShape(Rectangle())
          .foregroundStyle(selected ? Color.readingAccent(paper,scheme) : ink)
          .background(selected ? Color.readingAccent(paper,scheme).opacity(0.12):.clear,in:Capsule())
    }
    private func tool(_ title:String,_ icon:String,selected:Bool=false,action:@escaping ()->Void) -> some View {
        Button(action:action) { toolLabel(title,icon,selected:selected) }.buttonStyle(.plain)
    }

    private func play(_ paragraph:Int? = nil) {
        detached = false
        voice.start(issue,edition,index:index,from:paragraph)
    }

    private func move(_ next: Int) {
        guard articles.indices.contains(next), next != index else { return }
        let synchronize = listening && follow && !detached && voice.issue?.id == issue.id
        flush()
        tracking = nil
        sample.position = nil
        sample.progress = 0
        displayProgress = 0
        match = 0
        matches = []
        focusTarget = nil
        sample.offset = 0
        detached = false
        hidden = false
        blocks = []
        wordCount = 0
        restoreReady = false
        index = next
        if synchronize, let target=voice.articles.firstIndex(where:{$0.u == articles[next].u}) { voice.select(target,hold:voice.paused) }
    }

    private func flush() {
        guard let tracking, let start = since else { return }
        let now = Date()
        let seconds = listening && !voice.paused ? 0 : Int(min(now,sample.lastTouch.addingTimeInterval(120)).timeIntervalSince(start))
        since = now
        let first = sample.position ?? -1
        store.change { data in
            if seconds > 0 { data.visit(tracking,at:now,seconds:seconds) }
            if restoreReady && sample.position != nil && !blocks.isEmpty {
                if data.offsets == nil { data.offsets = [:] }
                data.offsets?[tracking.id] = Double(sample.offset)
                data.remember(tracking.id,position:first,total:blocks.count,percent:sample.progress)
                if data.positionEntries == nil { data.positionEntries = [:] }
                data.positionEntries?[tracking.id] = tracking
            }
        }
    }
}

struct ImagePreview:View {
    let url:URL
    @Environment(\.dismiss) private var dismiss
    @State private var scale = 1.0
    @State private var saved = 1.0
    var body:some View {
        GeometryReader { geo in
            ScrollView([.horizontal,.vertical]) {
                AsyncImage(url:url) { result in
                    if let image = result.image { image.resizable().scaledToFit() }
                    else if result.error != nil { Text("无法加载图片").foregroundStyle(.white) }
                    else { ProgressView().tint(.white) }
                }.frame(width:geo.size.width*scale,height:geo.size.height*scale)
            }.simultaneousGesture(MagnifyGesture().onChanged { value in
                scale = min(5,max(1,saved*value.magnification))
            }.onEnded { _ in saved = scale })
            .onTapGesture(count:2) { scale = scale > 1 ? 1:2; saved = scale }
        }.background(Color.black.ignoresSafeArea())
        .overlay(alignment:.topTrailing) { ClosePanel { dismiss() }.background(.regularMaterial,in:Circle()).padding() }
    }
}


private extension View {
    @ViewBuilder func readerInteraction(phase: @escaping (Bool)->Void, delta: @escaping (CGFloat)->Void) -> some View {
        if #available(iOS 18.0, *) {
            self.onScrollPhaseChange { _, next in phase(next == .interacting) }
                .onScrollGeometryChange(for:CGFloat.self,of:{ $0.contentOffset.y },action:{ previous,next in delta(next-previous) })
        } else {
            self.simultaneousGesture(DragGesture(minimumDistance:20).onChanged { _ in phase(true) }.onEnded { _ in phase(false) })
        }
    }
}
