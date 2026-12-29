import SwiftUI

@MainActor
final class PublicationDatesStore: ObservableObject {
    @Published private(set) var current: PublicationDates?
    @Published private(set) var refreshFailed = false
    @Published private(set) var lastSuccessfulRefresh:Date?
    private var task: Task<Void,Never>?
    private var lastRefresh: Date?
    private static let file = LocalFiles.root.appending(path: "managed-sources-v2.json")

    init() {
        for path in [Self.file, ReadingCache.starter.appending(path:"sources-v2.json")] {
            if let data = try? Data(contentsOf: path),
               let decoded = try? JSONDecoder().decode(PublicationDates.self, from:data),
               decoded.schema == 2,
               let registry = try? JSONDecoder().decode(ManagedSourceManifest.self,from:data),
               ManagedSourceRegistry.shared.apply(registry) {
                current = decoded
                break
            }
        }
    }
    func refresh(force: Bool = false) async {
        if let task { await task.value; return }
        if !force, let lastRefresh, Date().timeIntervalSince(lastRefresh) < 300 { return }
        let running = Task {
            defer { task = nil }
            let version = force ? String(Date().timeIntervalSince1970) : Library.stamp
            let request = URLRequest(url:Library.url(PublicationDates.path,version:version),cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12)
            guard let (data,response) = try? await URLSession.shared.data(for:request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let manifest = try? JSONDecoder().decode(PublicationDates.self,from:data),
                  let registry = try? JSONDecoder().decode(ManagedSourceManifest.self,from:data),
                  manifest.schema == 2, ManagedSourceRegistry.shared.apply(registry) else { if !Task.isCancelled { refreshFailed = true }; return }
            if current?.version != manifest.version { current = manifest }
            lastRefresh = Date()
            lastSuccessfulRefresh = lastRefresh
            refreshFailed = false
            try? FileManager.default.createDirectory(at:Self.file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try? data.write(to:Self.file,options:.atomic)
            await NewIssueReminder.shared.observe(registry)
        }
        task = running
        await running.value
    }
}
