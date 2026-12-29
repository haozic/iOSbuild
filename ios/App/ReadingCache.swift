import Foundation

actor ReadingCache {
    static let shared = ReadingCache()
    static let starter = Bundle.main.bundleURL.appending(path:"Starter",directoryHint:.isDirectory)
    private let root:URL
    private let bundled:URL
    private var catalogs:[Publication:[Issue]] = [:]
    private var tasks:[String:Task<Edition,Error>] = [:]
    private var refreshing:[Publication:Task<[Issue],Error>] = [:]
    private struct CatalogFile: Codable {
        let revision: String?
        let issues: [Issue]
    }
    private var generation = 0
    private let seedIndex: ReaderIndex?
    private var manifest: ReaderIndex?
    private var checked = ""
    private var paperTasks:[String:Task<[String:Edition],Error>] = [:]
    private var lastCheck:[Publication:String] = [:]

    init(root:URL = URL.cachesDirectory.appending(path:"Reader",directoryHint:.isDirectory), bundled:URL = ReadingCache.starter) {
        self.root = root
        self.bundled = bundled
        seedIndex = (try? Data(contentsOf:bundled.appending(path:"cache.json"))).flatMap {
            try? JSONDecoder().decode(ReaderIndex.self,from:$0)
        }
        if let data = try? Data(contentsOf:root.appending(path:"cache.json")),
           let saved = try? JSONDecoder().decode(ReaderIndex.self,from:data), saved.valid {
            manifest = saved
        } else { manifest = seedIndex }
    }

    private func decode<T:Decodable>(_ type:T.Type,_ url:URL) -> T? {
        guard let data = try? Data(contentsOf:url) else { return nil }
        return try? JSONDecoder().decode(type,from:data)
    }
    func versions(force:Bool) async -> [String:Revision] {
        let key = Library.stamp
        if !force, checked == key, let manifest { return manifest.versions }
        let epoch = generation
        let version = force ? String(Date().timeIntervalSince1970) : key
        if let next:ReaderIndex = try? await Library.fetch(ReaderIndex.path,version:version), next.valid {
            guard epoch == generation else { return [:] }
            checked = key
            manifest = next
            try? LocalFiles.write(next,to:root.appending(path:"cache.json"))
            return next.versions
        }
        if let legacy:[String:Revision] = try? await Library.fetch(Publication.versionsPath,version:version) {
            if epoch == generation { manifest = nil; checked = "" }
            return legacy
        }
        return manifest?.versions ?? [:]
    }

    func catalog(_ source:Publication) -> [Issue] {
        if let memory = catalogs[source] { return memory }
        let name = source.id + ".json"
        let bundledFile = bundled.appending(path:name)
        let diskFile = root.appending(path:name)
        let seed = decode([Issue].self,bundledFile) ?? []
        let stored = decode(CatalogFile.self,diskFile)
        let disk = stored?.issues ?? decode([Issue].self,diskFile) ?? []
        let baseline = seedIndex?.files[source.catalogPath]
        let preferSeed = !seed.isEmpty && baseline != nil && baseline == manifest?.files[source.catalogPath]
        let list = preferSeed ? Self.newest(seed,disk) : Self.newest(disk,seed)
        if !list.isEmpty {
            catalogs[source] = list
            let useDisk = !disk.isEmpty && list.first?.id == disk.first?.id &&
                (!preferSeed || list.first?.id != seed.first?.id)
            lastCheck[source] = useDisk ? stored?.revision : baseline
        }
        return list
    }
    static func newest(_ disk:[Issue],_ seed:[Issue]) -> [Issue] {
        guard let a = disk.first else { return seed }
        guard let b = seed.first else { return disk }
        return (a.year,a.number) >= (b.year,b.number) ? disk : seed
    }
    func refresh(_ source:Publication,version:String,force:Bool = false) async throws -> [Issue] {
        let existing = catalog(source)
        let token = manifest?.files[source.catalogPath] ?? (Publication.legacySettings[source.id] == nil ? source.managedRevision?.version:nil)
        let key = token ?? version
        if !force && lastCheck[source] == key && !existing.isEmpty { return existing }
        let epoch = generation
        if let task = refreshing[source] { return try await task.value }
        let task = Task { try await Library.issues(source,version:force ? version : key) }
        refreshing[source] = task
        defer { refreshing[source] = nil }
        let rows = try await task.value
        guard !rows.isEmpty else { throw LibraryError.unavailable }
        let list = Self.newest(rows,catalog(source))
        guard epoch == generation, rows.first?.id == list.first?.id else { return list }
        catalogs[source] = list
        lastCheck[source] = key
        try? LocalFiles.write(CatalogFile(revision:token,issues:list),to:root.appending(path:source.id+".json"))
        return list
    }
    func local(_ issue:Issue) -> Edition? {
        let file = issue.id + ".json"
        let cached = root.appending(path:file)
        let offline = LocalFiles.path(issue)
        if let cacheDate = try? cached.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
           let downloaded = try? offline.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
           cacheDate > downloaded, let fresh = decode(Edition.self,cached) { return fresh }
        if let book = try? LocalFiles.read(issue), !book.edition.readable.isEmpty { return book.edition }
        return decode(Edition.self,cached) ?? decode(Edition.self,bundled.appending(path:file))
    }
    func edition(_ issue:Issue,version:String,force:Bool = false) async throws -> Edition {
        let token = manifest?.files[issue.path] ?? (Publication.legacySettings[issue.source.id] == nil ? issue.source.managedRevision?.version:nil)
        if !force, let saved = local(issue), !saved.readable.isEmpty {
            if let token, saved.revision != token, tasks[issue.id] == nil {
                Task { _ = try? await self.edition(issue,version:token,force:true) }
            }
            return saved
        }
        if let pending = tasks[issue.id] { return try await pending.value }
        let epoch = generation
        let key = force ? version : (token ?? version)
        let task = Task<Edition,Error> {
            if issue.source == .studytimes {
                return try await self.paper(issue,version:key,token:token,epoch:epoch)
            }
            let current = self.catalog(issue.source).first { $0.id == issue.id } ?? issue
            var result = try await Library.edition(current,version:key)
            let catalogToken = self.manifest?.files[issue.source.catalogPath] ?? (Publication.legacySettings[issue.source.id] == nil ? issue.source.managedRevision?.version:nil)
            result.revision = self.lastCheck[issue.source] == catalogToken ? token : nil
            if epoch == self.generation && !result.readable.isEmpty &&
                result.articles.allSatisfy({ $0.h == .missing || !(result.bodies[$0.u] ?? "").isEmpty }) {
                try? LocalFiles.write(result,to:self.root.appending(path:issue.id+".json"))
                self.prune()
            }
            return result
        }
        tasks[issue.id] = task
        defer { tasks[issue.id] = nil }
        return try await task.value
    }

    // A ten-day shard contains several editions. Store each with the normal
    // per-day key so search, offline reading and the calendar share one copy.
    private func paper(_ issue:Issue,version:String,token:String?,epoch:Int) async throws -> Edition {
        let path = issue.path
        let key = path + "@" + version
        let batch:[String:Edition]
        if let pending = paperTasks[key] {
            batch = try await pending.value
        } else {
            let task = Task<[String:Edition],Error> {
                try await Library.fetch(path,version:version)
            }
            paperTasks[key] = task
            defer { paperTasks[key] = nil }
            batch = try await task.value
            if generation == epoch {
                for (date,value) in batch {
                    var day = value
                    let parts = date.split(separator:"-").compactMap { Int($0) }
                    guard parts.count == 3, parts[0] == issue.year, !day.readable.isEmpty else { continue }
                    let sibling = Issue(source:.studytimes,year:issue.year,number:parts[1]*100+parts[2],
                                        count:day.articles.count,articles:[])
                    guard sibling.date == date, sibling.path == path else { continue }
                    day.revision = token
                    try? LocalFiles.write(day,to:root.appending(path:sibling.id+".json"))
                }
                prune()
            }
        }
        guard var day = batch[issue.date], !day.readable.isEmpty else { throw LibraryError.unavailable }
        day.revision = token
        return day
    }
    func resolve(_ entry:Entry) async throws -> Download {
        let short = entry.issue
        let known = catalog(entry.source).first { $0.id == short.id }
        let saved = local(short)
        if let saved, saved.readable.contains(where:{ $0.u == entry.article.u }) {
            if let known, let token = manifest?.files[known.path], saved.revision != token {
                Task { _ = try? await self.edition(known,version:token,force:true) }
            }
            return Download(issue:Issue(source:entry.source,year:short.year,number:short.number,count:saved.articles.count,articles:entry.source == .studytimes ? [] : saved.articles),edition:saved)
        }
        var issue = known
        if issue == nil || (entry.source != .studytimes && issue?.articles.contains(where:{ $0.u == entry.article.u }) == false) {
            issue = try await refresh(entry.source,version:Library.stamp,force:true).first { $0.id == short.id }
        }
        guard let issue else { throw LibraryError.unavailable }
        let value = try await edition(issue,version:Library.stamp,force:saved != nil)
        return Download(issue:issue,edition:value)
    }
    func searchable(_ downloads:[Issue]) -> [Issue] {
        var list = downloads
        var known = Set(downloads.map(\.id))
        let fm = FileManager.default
        let files = Set([root,bundled].flatMap { (try? fm.contentsOfDirectory(atPath:$0.path)) ?? [] })
        for source in Publication.knownCases {
            for issue in catalog(source) where files.contains(issue.id+".json") && known.insert(issue.id).inserted {
                list.append(issue)
            }
        }
        return list.sorted { ($0.year,$0.number) > ($1.year,$1.number) }
    }

    func paperYear(_ year:String,revision:String) async throws -> [Article] {
        let epoch = generation
        let key = manifest?.files["\(Publication.studytimes.root)/years/\(year).json"] ?? revision
        let file = root.appending(path:"year"+year+".json")
        struct Saved:Codable { let revision:String; let rows:[Article] }
        let old = decode(Saved.self,file)
        if let old,old.revision == key { return old.rows }
        do {
            let rows:[Article] = try await Library.fetch("\(Publication.studytimes.root)/years/\(year).json",version:key)
            guard !rows.isEmpty else { throw LibraryError.unavailable }
            if generation == epoch { try? LocalFiles.write(Saved(revision:key,rows:rows),to:file) }
            return rows
        } catch {
            if let old { return old.rows }
            throw error
        }
    }

    func storage(clear:Bool) throws -> [Int64] {
        let fm = FileManager.default
        let folders = [root,URL.cachesDirectory.appending(path:"TextIndex"),bundled,LocalFiles.offline]
        var counts:[Int64] = []
        for (index,folder) in folders.enumerated() {
            let files = (try? fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.fileSizeKey])) ?? []
            var bytes:Int64 = 0
            for file in files where file.pathExtension == "json" || (index == 2 && file.pathExtension == "bits") {
                if clear && index < 2 { try fm.removeItem(at:file) }
                else { bytes += Int64((try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0) }
            }
            counts.append(bytes)
        }
        if clear { generation += 1; catalogs.removeAll(); lastCheck.removeAll(); checked = ""; manifest = nil }
        return counts
    }

    private func prune() {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at:root,includingPropertiesForKeys:[.contentModificationDateKey])) ?? []
        let files = urls.filter { $0.lastPathComponent.contains("-") }.map { url in
            (url,(try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast)
        }.sorted { $0.1 > $1.1 }
        for file in files.dropFirst(32) { try? fm.removeItem(at:file.0) }
    }
}
