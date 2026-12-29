import Foundation

struct PortablePart: Codable {
    let paragraph:Int
    let start:Int
    let text:String
    let paragraphText:String
    let before:String
    let after:String
}

// The outer envelope checks the exact payload string, independent of JSON key order.
struct PortableFile: Codable {
    let format:String
    let version:Int
    let payload:String
    let checksum:String

    struct Row:Codable {
        let articleId:String
        let mag:String
        let url:String
        let t:String
        let y:Int
        let i:Int
        let a:String
        let s:String
        var ts:Int64 = 0
        var tags:[String]?
        var ratio:Double?
        var paragraph:Int?
        var fraction:Double?
        var id:String?
        var text:String?
        var note:String?
        var color:Int?
        var unlined:Bool?
        var segments:[PortablePart]?

        init(_ entry:Entry) {
            let article = entry.article
            articleId = entry.id
            mag = entry.source.id
            url = article.u
            t = article.t
            y = article.y
            i = article.i
            a = article.a ?? ""
            s = article.s ?? ""
        }

        func entry() throws -> Entry? {
            guard articleId == mag + "|" + url, (0...32503680000000).contains(ts),
                  (0...1231).contains(i), y == 0 || (1900...2200).contains(y) else { throw LibraryError.unavailable }
            guard let source = Publication(rawValue:mag), source.isKnown else { return nil }
            guard let address = URL(string:url), ["http","https"].contains(address.scheme),
                  source.articleHosts.contains(address.host ?? ""), address.user == nil,
                  address.port == nil, url.utf16.count <= 4096 else { throw LibraryError.unavailable }
            guard i > 0, y > 0 else { return nil }
            return Entry(source:source,article:Article(h:nil,t:t,u:url,s:s,a:a,intro:nil,subtitle:nil,also:nil,y:y,i:i))
        }
    }
    struct Content:Codable {
        var favorites:[Row] = []
        var notes:[Row] = []
        var positions:[Row] = []
    }
    static func digest(_ value:String) -> String {
        let hash = value.utf16.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
        return String(hash,radix:16)
    }
    static func encode(_ records:Records) throws -> Data {
        var body = Content()
        var entries = records.positionEntries ?? [:]
        var dates = [String:Date]()
        for day in records.days.values {
            for visit in day.values {
                entries[visit.id] = visit.entry
                dates[visit.id] = max(dates[visit.id] ?? visit.last,visit.last)
            }
        }
        for f in records.favorites {
            entries[f.id] = f
            var row = Row(f)
            row.tags = records.tags[f.id] ?? []
            body.favorites.append(row)
        }
        for n in records.notes {
            entries[n.entry.id] = n.entry
            var row = Row(n.entry)
            row.id = n.portableID ?? n.id.uuidString
            row.ts = Int64((n.created.timeIntervalSince1970 * 1000).rounded())
            row.note = n.note
            row.text = n.quote
            row.color = n.color
            row.unlined = n.unlined ?? false
            row.segments = n.parts ?? [PortablePart(paragraph:n.paragraph,start:n.offset,text:n.quote,paragraphText:"",before:"",after:"")]
            body.notes.append(row)
        }
        for key in Set(records.positions.keys).union((records.progress ?? [:]).keys).sorted() {
            let pieces = key.split(separator:"|",maxSplits:1).map(String.init)
            guard pieces.count == 2, let source = Publication(rawValue:pieces[0]) else { throw LibraryError.unavailable }
            let placeholder = Article(h:nil,t:"",u:pieces[1],s:nil,a:nil,intro:nil,subtitle:nil,also:nil,y:0,i:0)
            var row = Row(entries[key] ?? Entry(source:source,article:placeholder))
            row.ratio = Double(records.progress?[key] ?? 0)/100
            row.paragraph = records.positions[key]
            row.ts = Int64(((dates[key]?.timeIntervalSince1970 ?? 0)*1000).rounded())
            body.positions.append(row)
        }
        let payload = String(decoding:try JSONEncoder().encode(body),as:UTF8.self)
        let file = PortableFile(format:"zhigeng-portable",version:1,payload:payload,checksum:digest(payload))
        let data = try JSONEncoder().encode(file)
        guard data.count <= 32*1024*1024 else { throw LibraryError.unavailable }
        _ = try file.decode()
        return data
    }

    func decode() throws -> (Records,Int) {
        guard format == "zhigeng-portable", version == 1, checksum == Self.digest(payload) else { throw LibraryError.unavailable }
        let body = try JSONDecoder().decode(Content.self,from:Data(payload.utf8))
        var records = Records()
        var skipped = 0
        var seen = Set<String>()
        for row in body.favorites {
            guard seen.insert(row.articleId).inserted, let tags = row.tags,
                  tags.allSatisfy({ $0.utf16.count <= 30 }) else { throw LibraryError.unavailable }
            guard let entry = try row.entry() else { skipped += 1; continue }
            records.favorites.append(entry)
            records.tags[entry.id] = tags
        }
        seen.removeAll()
        for row in body.notes {
            guard let id = row.id, seen.insert(id).inserted,
                  id.range(of:#"^[a-zA-Z0-9_.:-]{1,160}$"#,options:.regularExpression) != nil,
                  let quote = row.text, !quote.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  let note = row.note, let color = row.color, (0...3).contains(color),
                  let unlined = row.unlined, let parts = row.segments,
                  parts.allSatisfy({ !$0.text.isEmpty && (0...10000000).contains($0.paragraph) && (0..<10000000).contains($0.start) })
            else { throw LibraryError.unavailable }
            guard let entry = try row.entry() else { skipped += 1; continue }
            var mark = Mark(entry:entry,paragraph:parts.first?.paragraph ?? 0,offset:parts.first?.start ?? 0,quote:quote)
            mark.id = UUID(uuidString:id) ?? mark.id
            mark.note = note
            mark.portableID = id
            mark.parts = parts
            mark.unlined = unlined
            mark.color = color
            mark.created = Date(timeIntervalSince1970:Double(row.ts)/1000)
            records.notes.append(mark)
        }
        seen.removeAll()
        for row in body.positions {
            guard seen.insert(row.articleId).inserted, let ratio = row.ratio, (0...1).contains(ratio),
                  (0...10000000).contains(row.paragraph ?? 0), (0...1).contains(row.fraction ?? 0)
            else { throw LibraryError.unavailable }
            let entry = try row.entry()
            guard Publication(rawValue:row.mag)?.isKnown == true else { skipped += 1; continue }
            if records.progress == nil { records.progress = [:] }
            records.progress?[row.articleId] = Int((ratio*100).rounded())
            records.positions[row.articleId] = row.paragraph
            if let entry {
                if records.positionEntries == nil { records.positionEntries = [:] }
                records.positionEntries?[entry.id] = entry
            }
        }
        return (records,skipped)
    }
}

// Only derive display ranges for transferred marks. Keep the original note and ID intact.
extension Mark {
    func displayed(in blocks:[Paragraph]) -> [Mark] {
        guard let parts else { return [self] }
        let rows = blocks.map { $0.text.replacingOccurrences(of:"**",with:"") }
        let target = parts.isEmpty ? quote.components(separatedBy:.newlines).joined() : parts.map(\.text).joined()
        guard !target.isEmpty else { return [] }
        let full = rows.joined() as NSString
        var hit = full.range(of:target)
        guard hit.location != NSNotFound else { return [] }
        if full.range(of:target,options:.backwards).location != hit.location {
            guard let part = parts.first, rows.indices.contains(part.paragraph) else { return [] }
            let index = part.paragraph
            let start = part.start - (part.paragraphText.isEmpty ? blocks[index].prefixLength : 0)
            guard start >= 0, part.paragraphText.isEmpty || rows[index] == part.paragraphText else { return [] }
            hit.location = rows.prefix(index).reduce(0){ $0 + $1.utf16.count } + start
            guard NSMaxRange(hit) <= full.length, full.substring(with:hit) == target else { return [] }
        }
        var ranges:[Mark] = []
        var cursor = 0
        for (i,row) in rows.enumerated() {
            let part = NSIntersectionRange(hit,NSRange(location:cursor,length:row.utf16.count))
            if part.length > 0 {
                var mark = self
                mark.paragraph = i
                mark.offset = part.location - cursor + blocks[i].prefixLength
                mark.quote = full.substring(with:part)
                ranges.append(mark)
            }
            cursor += row.utf16.count
            if cursor >= NSMaxRange(hit) { break }
        }
        return ranges
    }
}
