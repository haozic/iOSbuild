import SwiftUI

struct CollectionHub: View {
    @EnvironmentObject private var store: Personal
    @StateObject private var review = ReadingReviewStore.shared
    private var labels: [String] { Set(store.records.tags.values.flatMap { $0 }).sorted() }
    var body: some View {
        List {
            Section {
                NavigationLink { CollectionPage(category:0) } label: { row("收藏文章","bookmark",store.records.favorites.count) }
                NavigationLink { CollectionPage(category:1) } label: { row("标注","highlighter",store.records.notes.filter { $0.unlined != true }.count) }
                NavigationLink { CollectionPage(category:2) } label: { row("想法","text.bubble",store.records.notes.filter { !$0.note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }.count) }
            }
            Section {
                NavigationLink { ReadingReviewPage(review:review) } label: { row("温故知新","clock.arrow.circlepath",review.pending(store.records.notes,today:ReadingReviewLedger.day(Date()))) }
                   .accessibilityIdentifier("collection-review")
                NavigationLink { tags } label: { row("标签","number",labels.count) }
                NavigationLink { RecentlyDeletedPage() } label: { row("最近删除","trash",store.records.recentlyDeleted?.count ?? 0) }
            }
        }.listStyle(.insetGrouped).navigationTitle("收藏").tint(Color.pageText)
    }
    private func row(_ title:String,_ symbol:String,_ count:Int) -> some View {
        HStack(spacing:12) {
            Image(systemName:symbol).font(.system(size:20,weight:.regular)).frame(width:26)
            Text(title)
            Spacer()
            Text(String(count)).monospacedDigit().foregroundStyle(.secondary)
        }.frame(minHeight:34)
    }
    private var tags: some View {
        List {
            ForEach(labels,id:\.self) { label in
                NavigationLink {
                    List(store.records.favorites.filter { store.records.tags[$0.id]?.contains(label) == true }) { ArticleLink(entry:$0) }
                        .navigationTitle(label).navigationBarTitleDisplayMode(.inline)
                } label: { row(label,"number",store.records.favorites.filter { store.records.tags[$0.id]?.contains(label) == true }.count) }
            }
        }.overlay { if labels.isEmpty { ContentUnavailableView("暂无标签",systemImage:"number") } }
        .navigationTitle("标签").navigationBarTitleDisplayMode(.inline)
    }
}
