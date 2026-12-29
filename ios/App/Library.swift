import Foundation

struct Publication: RawRepresentable, Codable, CaseIterable, Identifiable, Hashable {
    let rawValue: String
    init?(rawValue:String) {
        guard rawValue.range(of:#"^[a-z][a-z0-9]{1,30}$"#,options:.regularExpression) != nil else { return nil }
        self.rawValue = rawValue
    }
    init(from decoder:Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        guard let source = Self(rawValue:value) else { throw LibraryError.unavailable }
        self = source
    }
    func encode(to encoder:Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(rawValue)
    }
    // BEGIN SOURCES
    static let qs = Self(rawValue:"qs")!
    static let studytimes = Self(rawValue:"studytimes")!
    static let hqwg = Self(rawValue:"hqwg")!
    static let djyj = Self(rawValue:"djyj")!
    static let policy = Self(rawValue:"policy")!
    static let builtIns: [Self] = [.qs, .studytimes, .hqwg, .djyj, .policy]
    static let host = "https://paper.zhouhao.cn"
    static let versionsPath = "data/reader/versions.json"
    static let legacySettings: [String:(name:String,root:String,cover:String)] = [
        "qs": ("求是", "data/qs", "assets/img/cover_qs.jpg"),
        "studytimes": ("学习时报", "data/studytimes", "data/studytimes/cover.jpg"),
        "hqwg": ("红旗文稿", "data/hqwg", "assets/img/cover_hqwg.jpg"),
        "djyj": ("党建研究", "data", "assets/img/cover_djyj.jpg"),
        "policy": ("政策", "data/policy", "assets/img/cover_policy.jpg"),
    ]
    // END SOURCES
    static var allCases:[Self] { ManagedSourceRegistry.shared.available }
    static var knownCases:[Self] { ManagedSourceRegistry.shared.known }
    var id:String { rawValue }
    var descriptor:ManagedPublication? { ManagedSourceRegistry.shared.descriptor(id) }
    var name:String { descriptor?.name ?? Self.legacySettings[id]?.name ?? id }
    var publisher:String { descriptor?.publisher ?? "" }
    var description:String { descriptor?.desc ?? "" }
    var root:String { descriptor?.root ?? Self.legacySettings[id]?.root ?? "data/reader/sources/"+id }
    var cover:String { descriptor?.cover ?? Self.legacySettings[id]?.cover ?? "" }
    var kind:String { descriptor?.kind ?? (self == .studytimes ? "newspaper" : "magazine") }
    var isNewspaper:Bool { kind == "newspaper" }
    var isCollection:Bool { kind == "collection" }
    var isKnown:Bool { descriptor != nil || Self.legacySettings[id] != nil }
    var managedRevision:Revision? { descriptor?.revision?.value }
    var available:Bool { Self.allCases.contains(self) }
    var articleHosts:[String] {
        descriptor?.hosts ?? ["qs":["qstheory.cn","www.qstheory.cn"],"hqwg":["www.qstheory.cn"],
            "djyj":["djyj.12371.cn"],"studytimes":["paper.studytimes.cn"],"policy":["www.policy.net.cn"]][id] ?? []
    }
}

struct Article: Codable, Identifiable {
    enum Availability: String, Codable {
        case available, missing
        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let key = try? value.decode(String.self), let state = Self(rawValue: key) { self = state; return }
            if let flag = try? value.decode(Bool.self) {
                self = flag ? .available : .missing
            } else {
                self = try value.decode(Int.self) == 0 ? .missing : .available
            }
        }
    }
    let h: Availability?
    let t: String
    let u: String
    let s: String?
    let a: String?
    let intro:String?
    let subtitle:String?
    let also:[String]?
    let y: Int
    let i: Int
    var id: String { u }
    var author: String { (a ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    var section: String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct Issue: Codable, Identifiable {
    let source: Publication
    let year: Int
    let number: Int
    let count: Int
    let articles: [Article]
    var id: String { "\(source.rawValue)-\(year)-\(number)" }
    var date: String { String(format: "%04d-%02d-%02d", year, number / 100, number % 100) }
    var label: String {
        if source.isNewspaper { return "\(year)年\(number / 100)月\(number % 100)日" }
        if source.isCollection { return "\(year)年\(number)月" }
        return "\(year)年第\(number)期"
    }
    var shortLabel:String {
        if source.isNewspaper { return "\(number / 100)月\(number % 100)日" }
        if source.isCollection { return "\(number)月" }
        return "第 \(number) 期"
    }
    var included:Bool { Self.files.contains(id+".json") }
    private static let files = Set((try? FileManager.default.contentsOfDirectory(atPath:ReadingCache.starter.path)) ?? [])
    var path: String {
        if source == .studytimes {
            let part = min(3, (number % 100 + 9) / 10)
            return "\(source.root)/issues/\(date.prefix(7))-\(part).json"
        }
        return "\(source.root)/issues/\(year)-\(number).json"
    }
}

struct Edition: Codable {
    let articles: [Article]
    let bodies: [String: String]
    var revision: String? = nil
    var readable: [Article] {
        articles.filter { !(bodies[$0.u] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

struct PaperIndex: Decodable {
    struct Day: Decodable { let date: String; let count: Int }
    let months: [String: [Day]]
}

struct ReaderIndex: Codable {
    static let path = "data/reader/cache.json"
    let schema: Int
    let versions: [String:Revision]
    let files: [String:String]
    var valid: Bool {
        schema == 1 && Publication.builtIns.allSatisfy { source in
            versions[source.id]?.latest.count == 2 && files[source.catalogPath]?.count == 16
        }
    }
}

extension Publication {
    var catalogPath: String { descriptor?.catalog ?? root + (self == .studytimes ? "/catalog.json" : "/meta.json") }
}

struct Revision: Codable {
    let latest: [Int]
    let version: String
    let cover: String?
}

enum LibraryError: Error { case unavailable }

enum Library {
    static func url(_ path: String, version: String) -> URL {
        URL(string: "\(Publication.host)/\(path)")!.appending(queryItems: [URLQueryItem(name: "v", value: version)])
    }

    static func fetch<T: Decodable>(_ path: String, version: String) async throws -> T {
        let request = URLRequest(url: url(path, version: version), timeoutInterval: 12)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw LibraryError.unavailable }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func issues(_ source: Publication, version: String) async throws -> [Issue] {
        guard source.isKnown else { throw LibraryError.unavailable }
        if source == .studytimes {
            let index: PaperIndex = try await fetch("\(source.root)/catalog.json", version: version)
            return paperIssues(index)
        }
        let entries: [Article] = try await fetch(source.catalogPath, version: version)
        return magazineIssues(source, entries)
    }

    static func paperIssues(_ index: PaperIndex) -> [Issue] {
        index.months.values.flatMap { $0 }.compactMap { day -> Issue? in
            let parts = day.date.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return Issue(source: .studytimes, year: parts[0], number: parts[1]*100 + parts[2],
                         count: day.count, articles: [])
        }.sorted { $0.date > $1.date }
    }

    static func magazineIssues(_ source: Publication, _ articles: [Article]) -> [Issue] {
        Dictionary(grouping: articles, by: { $0.y * 100 + $0.i }).values.compactMap { rows -> Issue? in
            guard let first = rows.first else { return nil }
            return Issue(source: source, year: first.y, number: first.i, count: rows.count, articles: rows)
        }.sorted { ($0.year, $0.number) > ($1.year, $1.number) }
    }

    static func edition(_ issue: Issue, version: String) async throws -> Edition {
        guard issue.source.isKnown else { throw LibraryError.unavailable }
        if issue.source == .studytimes {
            let batch: [String: Edition] = try await fetch(issue.path, version: version)
            guard let edition = batch[issue.date] else { throw LibraryError.unavailable }
            return edition
        }
        if issue.articles.allSatisfy({ $0.h == .missing }) {
            return Edition(articles: issue.articles, bodies: [:])
        }
        let bodies: [String: String] = try await fetch(issue.path, version: version)
        return Edition(articles: issue.articles, bodies: bodies)
    }
}

struct Plate:Identifiable {
    let id:String
    var rows:[Article] = []
    var number:String { id.components(separatedBy:"：").first?.replacingOccurrences(of:"版",with:"") ?? "" }
    var topic:String { id.components(separatedBy:"：").dropFirst().joined(separator:"：") }
    static func group(_ rows:[Article]) -> [Plate] {
        var names = Set<String>()
        for row in rows {
            names.insert(row.section)
            names.formUnion(row.also ?? [])
        }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { name in
            var seen = Set<String>()
            let articles = rows.filter { ($0.section == name || ($0.also ?? []).contains(name)) && seen.insert($0.u).inserted }
            return Plate(id:name,rows:articles)
        }
    }
}
