import Foundation

struct Archive: Codable {
    let version: Int
    let created: Date
    let records: Records
    let preferences: Data
    let listening: [String:Double]?
    let reviewLedger:ReadingReviewLedger?
    static let keys = ["justified","tracking","mediumText","redTitles","paragraphGap","keepAwake","hideOnScroll","font","size","spacing","margin","indent","paper","appearance","sources","speed","voiceID","autoplay","followVoice","collapseIssues","newBadges","shelfOrder","showReadingProgress","showPublicationDate","readerDynamicType","disabledNewBadgeSources"]
    static let rollback = LocalFiles.root.appending(path:"before-restore.json")

    init(_ data: Records, defaults: UserDefaults = .standard) throws {
        version = 1
        created = Date()
        records = data
        let reviewPath = LocalFiles.root.appending(path:"review-v1.json")
        if FileManager.default.fileExists(atPath:reviewPath.path) {
            let saved = (try? Data(contentsOf:reviewPath)).flatMap { try? JSONDecoder().decode(ReadingReviewLedger.self,from:$0) }
            reviewLedger = saved?.valid == true ? saved : nil
        } else { reviewLedger = ReadingReviewLedger() }
        listening = defaults.dictionaryRepresentation().reduce(into:[String:Double]()) { result,pair in
            if Self.listeningKey(pair.key),let value = pair.value as? Double { result[pair.key] = value }
        }
        var prefs = [String:Any]()
        for key in Self.keys { prefs[key] = defaults.object(forKey:key) }
        preferences = try PropertyListSerialization.data(fromPropertyList:prefs,format:.binary,options:0)
    }
    static func listeningKey(_ key:String) -> Bool {
        key.range(of:#"^(listen\.[0-9]{4}-[0-9]{2}-[0-9]{2}|(speech|sentence)\.https?://.+)$"#,options:.regularExpression) != nil
    }
    func validated() throws -> [String:Any] {
        guard version == 1,
              reviewLedger?.valid ?? true,
              listening?.allSatisfy({ Self.listeningKey($0.key) && (-1...10000000).contains($0.value) }) ?? true,
              let prefs = try PropertyListSerialization.propertyList(from:preferences,format:nil) as? [String:Any],
              Set(prefs.keys).isSubset(of:Set(Self.keys)),
              records.notes.allSatisfy({ (0...3).contains($0.color) && $0.offset >= 0 && $0.offset < 10_000_000 && $0.paragraph >= 0 && !$0.quote.isEmpty }),
              records.days.values.allSatisfy({ day in day.values.allSatisfy { (0...864000).contains($0.seconds) && (0...864000).contains($0.listenSeconds ?? 0) && (0...1000000).contains($0.count) } }),
              records.offsets?.values.allSatisfy({ (0...10000000).contains($0) }) ?? true,
              records.progress?.values.allSatisfy({ (0...100).contains($0) }) ?? true,
              Set(records.notes.map(\.id)).count == records.notes.count else { throw LibraryError.unavailable }
        let ranges:[String:ClosedRange<Double>] = ["tracking":0...2,"paragraphGap":0...2,"appearance":0...2,"size":15...30,"spacing":0.2...0.8,"margin":14...32,"paper":0...6,"speed":0.75...1.75]
        for (key,value) in prefs {
            if let range = ranges[key] {
                guard let number = value as? NSNumber, range.contains(number.doubleValue) else { throw LibraryError.unavailable }
            } else if ["font","sources","voiceID","shelfOrder","disabledNewBadgeSources"].contains(key) {
                guard value is String else { throw LibraryError.unavailable }
            } else if !(value is Bool) { throw LibraryError.unavailable }
        }
        guard Set((records.recentlyDeleted ?? []).map(\.id)).count == (records.recentlyDeleted?.count ?? 0),
              records.recentlyDeleted?.allSatisfy({ row in
            row.mark.map { (0...3).contains($0.color) && $0.offset >= 0 && $0.paragraph >= 0 && $0.entry.id == row.entry.id } ?? true
        }) ?? true else { throw LibraryError.unavailable }
        let entries = records.favorites + records.notes.map(\.entry) + records.days.values.flatMap { $0.values.map(\.entry) } + (records.recentlyDeleted ?? []).map(\.entry)
        guard entries.allSatisfy({ (1900...2200).contains($0.article.y) && (1...1231).contains($0.article.i) &&
            ["https","http"].contains(URL(string:$0.article.u)?.scheme ?? "") }) else { throw LibraryError.unavailable }
        return prefs
    }
}

extension Records {
    mutating func merge(_ other:Records) {
        var ids = Set(favorites.map(\.id))
        let localDeleted=Set((recentlyDeleted ?? []).map(\.id))
        for item in other.favorites where !localDeleted.contains("favorite:"+item.id) && ids.insert(item.id).inserted { favorites.append(item) }
        for (id,values) in other.tags where !localDeleted.contains("favorite:"+id) { tags[id] = Set((tags[id] ?? []) + values).sorted() }
        var seen = Set(notes.map(\.id))
        var transferred = Set(notes.map(\.transferID))
        for note in other.notes where !localDeleted.contains("mark:"+note.transferID) && seen.insert(note.id).inserted && transferred.insert(note.transferID).inserted {
            notes.append(note)
        }
        notes.sort { $0.created > $1.created }
        let active=Set(favorites.map{"favorite:"+$0.id}+notes.map{"mark:"+$0.transferID})
        var trash=recentlyDeleted ?? []
        var trashIDs=Set(trash.map(\.id))
        for row in other.recentlyDeleted ?? [] where !active.contains(row.id) && trashIDs.insert(row.id).inserted { trash.append(row) }
        recentlyDeleted=trash.sorted{$0.deletedAt>$1.deletedAt}
        pinned = (pinned ?? []).union(other.pinned ?? []).intersection(Set(favorites.map(\.id)))
        for (key,value) in other.offsets ?? [:] where positions[key] == nil && progress?[key] == nil {
            if offsets == nil { offsets = [:] }
            offsets?[key] = value
        }
        let existing = Set(positions.keys).union((progress ?? [:]).keys)
        for (id,value) in other.positions where !existing.contains(id) { positions[id] = value }
        if progress == nil { progress = [:] }
        for (id,value) in other.progress ?? [:] where !existing.contains(id) { progress?[id] = value }
        if let extra = other.positionEntries {
            positionEntries = (positionEntries ?? [:]).merging(extra) { local,_ in local }
        }
        for (date,visits) in other.days {
            days[date,default:[:]].merge(visits) { local,incoming in
                var result = local
                result.last = max(local.last,incoming.last)
                result.seconds = max(local.seconds,incoming.seconds)
                if local.listenSeconds != nil || incoming.listenSeconds != nil { result.listenSeconds=max(local.listenSeconds ?? 0,incoming.listenSeconds ?? 0) }
                result.count = max(local.count,incoming.count)
                return result
            }
        }
    }
}

extension Mark {
    var markdown:String {
        let quoteLines = quote.replacingOccurrences(of:"\n",with:"\n> ")
        return "## \(entry.article.t)\n\n\(note)\n\n> \(quoteLines)\n\n\(entry.subtitle) · \(Records.key(created))\n\n\(entry.article.u)"
    }
}
