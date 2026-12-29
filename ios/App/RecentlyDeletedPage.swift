import SwiftUI

struct RecentlyDeletedPage:View {
    @EnvironmentObject private var store:Personal
    @State private var pendingDelete:DeletedReadingItem?
    var body:some View {
        List {
            let entries=store.records.recentlyDeleted ?? []
            if entries.isEmpty { ContentUnavailableView("暂无最近删除",systemImage:"trash") }
            ForEach(entries) { item in
                VStack(alignment:.leading,spacing:8) {
                    Text(item.mark.map{$0.unlined == true ? "想法":"标注"} ?? "收藏文章").font(.caption).foregroundStyle(Color.detailText)
                    Text(item.mark?.quote ?? item.entry.article.t).font(.body).lineLimit(3)
                    Text(item.entry.subtitle).font(.caption).foregroundStyle(Color.detailText)
                    HStack {
                        Text(item.deletedAt,style:.date).font(.caption).foregroundStyle(Color.detailText)
                        Spacer()
                        Button("恢复") { store.change { $0.restoreDeleted(item.id) } }.buttonStyle(.bordered)
                        Button("永久删除",role:.destructive) { pendingDelete=item }.buttonStyle(.borderless)
                    }
                }.padding(.vertical,6)
                .swipeActions(allowsFullSwipe:false) {
                    Button("恢复") { store.change{ $0.restoreDeleted(item.id) } }.tint(.blue)
                    Button("永久删除",role:.destructive) { pendingDelete=item }
                }
            }
        }.navigationTitle("最近删除").navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("永久删除后无法恢复",isPresented:Binding(get:{pendingDelete != nil},set:{if !$0 {pendingDelete=nil}}),titleVisibility:.visible,presenting:pendingDelete) { item in
                Button("永久删除",role:.destructive) { store.change{ $0.permanentDelete(item.id) } }
                Button("取消",role:.cancel) {}
            }
    }
}
