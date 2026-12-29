import SwiftUI

private extension Mark {
    var reviewItem:ReadingReviewItem { .init(id:transferID,created:created,defaultPriority:color == 3) }
}

@MainActor
final class ReadingReviewStore:ObservableObject {
    static let shared = ReadingReviewStore()
    @Published private(set) var ledger=ReadingReviewLedger()
    @Published private(set) var error:String?
    private let file:URL
    private var locked=false

    init(file:URL = LocalFiles.root.appending(path:"review-v1.json")) {
        self.file=file
        guard FileManager.default.fileExists(atPath:file.path) else { return }
        do {
            let saved=try JSONDecoder().decode(ReadingReviewLedger.self,from:Data(contentsOf:file))
            guard saved.valid else { throw CocoaError(.fileReadCorruptFile) }
            ledger=saved
        } catch {
            locked=true
            self.error="回顾记录读取失败，已保留原文件并暂停写入。"
        }
    }

    func queue(_ marks:[Mark],today:String)->[Mark] {
        // Never surface deleted notes; only existing highlights and ideas
        // are eligible. Mark identities stay stable across portable imports.
        let eligible=marks.filter { !$0.quote.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ||
            !$0.note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
        var rows=[String:Mark]()
        for mark in eligible where rows[mark.transferID] == nil { rows[mark.transferID]=mark }
        return ledger.queue(eligible.map(\.reviewItem),today:today).compactMap { rows[$0.id] }
    }

    func priority(_ mark:Mark)->Bool { ledger.priority(mark.reviewItem) }
    func interval(_ mark:Mark)->Int { ledger.interval(mark.reviewItem,known:true) }
    func pending(_ marks:[Mark],today:String=ReadingReviewLedger.day(Date()))->Int { queue(marks,today:today).count }

    @discardableResult func grade(_ mark:Mark,known:Bool,now:Date=Date())->Bool {
        var next=ledger
        guard next.grade(mark.reviewItem,known:known,at:now) else { return false }
        return commit(next)
    }
    @discardableResult func toggle(_ mark:Mark)->Bool {
        var next=ledger
        next.togglePriority(mark.reviewItem)
        return commit(next)
    }

    func restore(_ incoming:ReadingReviewLedger,replace:Bool)->Bool {
        guard incoming.valid else { return false }
        var next = ledger
        if replace { next = incoming } else { next.merge(incoming) }
        return commit(next)
    }

    private func commit(_ next:ReadingReviewLedger)->Bool {
        guard !locked else { return false }
        do {
            try LocalFiles.write(next,to:file)
            ledger=next
            error=nil
            return true
        } catch { self.error="回顾进度保存失败，请检查设备剩余空间。"; return false }
    }
}

struct ReadingReviewPage:View {
    @EnvironmentObject private var personal:Personal
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @ObservedObject var review:ReadingReviewStore
    var restrictedIDs:Set<String>? = nil
    @State private var today=ReadingReviewLedger.day(Date())
    @State private var selected:String?
    @State private var revealed=false
    @State private var busy=false
    @State private var feedback=0

    private var notes:[Mark] {
        personal.records.notes.filter { restrictedIDs?.contains($0.transferID) ?? true }
    }
    private var queue:[Mark] { review.queue(notes,today:today) }
    private var completed:Int { review.ledger.completed(today) }
    private var item:Mark? { queue.first { $0.transferID == selected } ?? queue.first }
    private var index:Int { queue.firstIndex { $0.transferID == item?.transferID } ?? 0 }

    var body:some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    progress
                    if let item {
                        quoteCard(item)
                        if !item.note.isEmpty && item.unlined != true { thoughtCard(item) }
                        Text("摘录于 "+item.created.formatted(.dateTime.year().month().day()))
                            .font(.footnote).foregroundStyle(Color.detailText)
                        if queue.count > 1 { navigationRow }
                    } else { finished }
                    if let error=review.error {
                        Text(error).font(.footnote).foregroundStyle(Color.selectedInk)
                            .padding(12).background(Color.selectionFill,in:RoundedRectangle(cornerRadius:12))
                    }
                }
                .padding(.horizontal,20).padding(.vertical,24).frame(maxWidth:600).frame(maxWidth:.infinity)
                .id("review-top")
            }
            .onChange(of:item?.transferID) { _,_ in revealed=false; proxy.scrollTo("review-top",anchor:.top) }
        }
        .background(Color.pageBase)
        .navigationTitle("温故知新")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge:.bottom,spacing:0) {
            if let item { rating(item) }
        }
        .sensoryFeedback(.success,trigger:feedback)
        .onAppear { refreshDay() }
        .onChange(of:phase) { _,value in if value == .active { refreshDay() } }
    }

    private var progress:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("今日回顾").font(.headline)
                Spacer()
                Text("已完成 \(completed) / \(max(completed + queue.count,1))")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Color.detailText)
            }
            ProgressView(value:Double(completed),total:Double(max(1,completed+queue.count)))
                .tint(Color.readerAccent).accessibilityLabel("今日回顾进度")
        }
        .padding(18).frame(maxWidth:.infinity,alignment:.leading)
        .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:18))
    }

    private func quoteCard(_ mark:Mark)->some View {
        VStack(alignment:.leading,spacing:16) {
            Image(systemName:mark.unlined == true ? "quote.bubble":"quote.opening")
                .font(.title3).foregroundStyle(Color.readerAccent).accessibilityHidden(true)
            Text(mark.quote.isEmpty || (mark.unlined == true && !mark.note.isEmpty) ? mark.note : mark.quote)
                .font(.title2).lineSpacing(7).foregroundStyle(Color.primary).fixedSize(horizontal:false,vertical:true)
            Divider()
            NavigationLink {
                OpenEntry(entry:mark.entry,mark:mark,query:"")
            } label: {
                HStack(alignment:.center,spacing:12) {
                    VStack(alignment:.leading,spacing:6) {
                        Text(mark.entry.article.t).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                        Text(mark.entry.subtitle).font(.caption).foregroundStyle(Color.detailText)
                    }.multilineTextAlignment(.leading)
                    Spacer(minLength:4)
                    Image(systemName:"chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Color.detailText)
                }.frame(minHeight:44)
            }.buttonStyle(.plain).accessibilityHint("查看摘录所在文章")
        }
        .padding(22).frame(maxWidth:.infinity,alignment:.leading)
        .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:22))
    }

    private func thoughtCard(_ mark:Mark)->some View {
        VStack(alignment:.leading,spacing:12) {
            Button {
                revealed.toggle()
            } label: {
                HStack {
                    Label("我的想法",systemImage:"text.bubble")
                    Spacer()
                    Image(systemName:revealed ? "chevron.up":"chevron.down")
                }.font(.subheadline.weight(.medium)).foregroundStyle(Color.primary).frame(minHeight:44)
            }.buttonStyle(.plain).accessibilityHint(revealed ? "收起想法":"显示摘录时的想法")
            if revealed {
                Divider()
                Text(mark.note).font(.body).lineSpacing(5).foregroundStyle(Color.primary)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }
        .padding(.horizontal,18).padding(.vertical,8)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:18))
    }

    private var navigationRow:some View {
        HStack {
            Button { page(-1) } label: { Label("上一条",systemImage:"chevron.left").frame(minHeight:44) }
                .disabled(index == 0 || busy)
            Spacer()
            Text("\(index+1) / \(queue.count)").font(.caption.monospacedDigit()).foregroundStyle(Color.detailText)
            Spacer()
            Button { page(1) } label: { Label("下一条",systemImage:"chevron.right").frame(minHeight:44) }
                .disabled(index+1 >= queue.count || busy)
        }.buttonStyle(.borderless).foregroundStyle(Color.readerAccent)
    }

    private var finished:some View {
        VStack(spacing:16) {
            Image(systemName:completed > 0 ? "checkmark.circle.fill":"clock.badge.checkmark")
                .font(.system(size:48)).foregroundStyle(Color.readerAccent)
            Text(completed >= ReadingReviewLedger.dailyLimit ? "今日回顾已完成": completed > 0 ? "本轮回顾已完成":"今天暂无待回顾的笔记")
                .font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            if completed > 0 {
                Text("今天已回顾 \(completed) 条笔记").font(.subheadline).foregroundStyle(Color.detailText)
            } else {
                Text("保存的标注与想法会按复习进度出现。").font(.subheadline).foregroundStyle(Color.detailText)
            }
            Button("返回收藏") { dismiss() }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
        .frame(maxWidth:.infinity).padding(.vertical,38)
    }

    private func rating(_ mark:Mark)->some View {
        HStack(spacing:12) {
            Button {
                rate(mark,known:false)
            } label:{
                VStack(spacing:5) {
                    Text("再看看").font(.headline)
                    Text("明天回顾").font(.caption)
                }.frame(maxWidth:.infinity,minHeight:58).padding(.horizontal,6)
            }.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius:15))
            Button {
                rate(mark,known:true)
            } label:{
                VStack(spacing:5) {
                    Text("已掌握").font(.headline)
                    Text("\(review.interval(mark)) 天后回顾").font(.caption)
                }.frame(maxWidth:.infinity,minHeight:58).padding(.horizontal,6)
            }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius:15))
        }
        .tint(Color.readerAccent)
        .disabled(busy)
        .padding(.horizontal,18).padding(.top,10).padding(.bottom,5)
        .frame(maxWidth:600).frame(maxWidth:.infinity)
        .background(.bar)
    }

    private func refreshDay() {
        let current=ReadingReviewLedger.day(Date())
        if today != current { today=current; selected=nil; revealed=false }
    }

    private func page(_ offset:Int) {
        let next=index+offset
        if queue.indices.contains(next) { selected=queue[next].transferID }
    }

    private func rate(_ mark:Mark,known:Bool) {
        guard !busy, item?.transferID == mark.transferID else { return }
        let now=Date()
        guard ReadingReviewLedger.day(now) == today else { refreshDay(); return }
        guard notes.contains(where:{$0.transferID == mark.transferID}) else { return }
        busy=true
        let oldIndex=index
        if review.grade(mark,known:known,now:now) {
            selected=queue.isEmpty ? nil : queue[min(oldIndex,queue.count-1)].transferID
            revealed=false
            feedback += 1
        }
        Task { try? await Task.sleep(for:.milliseconds(300)); busy=false }
    }
}
