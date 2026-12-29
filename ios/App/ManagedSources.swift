import Foundation

struct ManagedSourceManifest: Codable {
    let schema:Int
    let version:String
    let sources:[ManagedPublication]
}
struct ManagedPublication: Codable {
    struct Platforms:Codable { let web:Bool?; let mini:Bool?; let ios:Bool? }
    struct RemoteRevision:Codable {
        let latest:[Int]?
        let date:String?
        let version:String
        let cover:String?
        enum CodingKeys:String,CodingKey { case latest,version,cover }
        init(from decoder:Decoder) throws {
            let c = try decoder.container(keyedBy:CodingKeys.self)
            version = try c.decode(String.self,forKey:.version)
            cover = try c.decodeIfPresent(String.self,forKey:.cover)
            latest = try? c.decode([Int].self,forKey:.latest)
            date = try? c.decode(String.self,forKey:.latest)
        }
        func encode(to encoder:Encoder) throws {
            var c = encoder.container(keyedBy:CodingKeys.self)
            if let latest { try c.encode(latest,forKey:.latest) } else { try c.encodeIfPresent(date,forKey:.latest) }
            try c.encode(version,forKey:.version)
            try c.encodeIfPresent(cover,forKey:.cover)
        }
        var value:Revision? {
            if let latest, latest.count == 2 { return Revision(latest:latest,version:version,cover:cover) }
            if let date {
                let parts=date.split(separator:"-").compactMap { Int($0) }
                if parts.count == 3 { return Revision(latest:[parts[0],parts[1]*100+parts[2]],version:version,cover:cover) }
            }
            return nil
        }
    }
    let id:String
    let name:String
    let publisher:String?
    let desc:String?
    let kind:String
    let enabled:Bool
    let platforms:Platforms?
    let adapter:String
    let hosts:[String]
    let root:String?
    let catalog:String?
    let cover:String?
    let revision:RemoteRevision?
    var iosEnabled:Bool { enabled && (platforms?.ios ?? Publication.legacySettings.keys.contains(id)) }
    var valid:Bool {
        guard Publication(rawValue:id) != nil, !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              name.count <= 60, !hosts.isEmpty, hosts.count <= 20,
              hosts.allSatisfy({ $0.range(of:#"^[a-z0-9.-]+$"#,options:.regularExpression) != nil }),
              let revision, revision.version.range(of:#"^[a-zA-Z0-9_-]{1,128}$"#,options:.regularExpression) != nil,
              revision.value != nil else { return false }
        if let builtIn = Publication.legacySettings[id] {
            let expectedKind = id == "studytimes" ? "newspaper":"magazine"
            let path = builtIn.root + (id == "studytimes" ? "/catalog.json" : "/meta.json")
            return adapter == "legacy" && kind == expectedKind &&
                (root == nil || root == builtIn.root) && (catalog == nil || catalog == path) && cover == builtIn.cover
        }
        let base="data/reader/sources/"+id
        let expected = id == "speeches" ? adapter == "speech-library" && kind == "collection" : adapter == "edition-v1" && ["magazine","newspaper"].contains(kind)
        let covers = [base+"/cover.jpg",base+"/cover.png",base+"/cover.svg"] + (id == "speeches" ? ["assets/img/cover_speeches.jpg"]:[])
        return expected && root == base && catalog == base+"/meta.json" && cover.map(covers.contains) == true
    }
}

// Store only validated first-party relative paths. A record's encoded source is
// still its stable ID, so old backups and newly hidden sources remain readable.
final class ManagedSourceRegistry: @unchecked Sendable {
    static let shared = ManagedSourceRegistry()
    private let lock=NSLock()
    private var rows:[String:ManagedPublication]=[:]
    private var active:[Publication] = Publication.builtIns

    var available:[Publication] { lock.lock(); defer { lock.unlock() }; return active }
    var known:[Publication] {
        lock.lock(); defer { lock.unlock() }
        return Publication.builtIns + rows.keys.sorted().compactMap { id in
            Publication.legacySettings[id] == nil ? Publication(rawValue:id) : nil
        }
    }
    func descriptor(_ id:String) -> ManagedPublication? { lock.lock(); defer { lock.unlock() }; return rows[id] }
    @discardableResult func apply(_ manifest:ManagedSourceManifest) -> Bool {
        let ids=manifest.sources.map(\.id)
        guard manifest.schema == 2, manifest.sources.count <= 500, Set(ids).count == ids.count,
              Set(Publication.builtIns.map(\.id)).isSubset(of:Set(ids)),
              manifest.sources.allSatisfy(\.valid) else { return false }
        lock.lock(); defer { lock.unlock() }
        for row in manifest.sources { rows[row.id] = row }
        active = manifest.sources.filter(\.iosEnabled).compactMap { Publication(rawValue:$0.id) }
        return true
    }
}
