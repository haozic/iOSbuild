import Foundation

// Local-only article export. The document body is the same parsed article the
// reader displays, never fetched or reconstructed by the exporter.
enum ArticleExportFormat: String, CaseIterable, Identifiable {
    case word = "Word", markdown = "Markdown"
    var id: String { rawValue }
    var fileExtension: String { self == .word ? "docx" : "md" }
}
struct ArticleExportRequest: Identifiable {
    let id = UUID()
    let issue: Issue
    let article: Article
    let body: String
    let notes: [Mark]
}
struct ArticleExportOptions {
    var marks = false
    var thoughts = false
}
enum ArticleExportFailure: LocalizedError {
    case noBody, tooLarge
    var errorDescription: String? {
        switch self {
        case .noBody: return "本篇暂无可导出的正文"
        case .tooLarge: return "文档内容超过导出大小限制"
        }
    }
}

enum ArticleExporter {
    static let copyright = "本文通过「知更助手」导出，版权归原刊物或相关权利人所有。"
    static let layoutNotice = "导出文档采用自动排版，可能与官网原文版式有所差异，请以官网原文为准。"
    private struct Marker {
        let native: String
        let fill: String
        let ink: String
    }
    private static let colors = [
        Marker(native:"green",fill:"BCE8C9",ink:"185D35"),
        Marker(native:"yellow",fill:"FFF099",ink:"795000"),
        Marker(native:"cyan",fill:"BEDFFF",ink:"174D8A"),
        Marker(native:"magenta",fill:"F6C7DB",ink:"721649")
    ]
    private static func marker(_ i:Int) -> Marker { colors.indices.contains(i) ? colors[i] : colors[0] }
    private static let bodyFont = "仿宋", titleFont = "方正小标宋简体", kaiFont = "楷体", songFont = "宋体", heiFont = "黑体", latinFont = "Times New Roman"
    private struct Segment {
        let text: String
        let bold: Bool
        let color: Int?
        let ideas: [UUID]
    }
    private struct Block {
        let segments: [Segment]
        let alignment: String
        let level: Int
        let indent: Bool
    }
    private struct Model {
        let source: String
        let title: String
        let intro: String
        let subtitle: String
        let author: String
        let url: String?
        let blocks: [Block]
        let notes: [Mark]
        let orphans: [Mark]
        let options: ArticleExportOptions
    }
    private struct Span {
        let note: Mark
        let paragraph: Int
        let range: NSRange
    }
    static func fileName(_ title: String, format: ArticleExportFormat) -> String {
        let safe = clean(title).replacingOccurrences(of:#"[\\/:*?"<>|\x00-\x1f]"#,with:"_",options:.regularExpression)
            .trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:".")))
        // Leave room for the UTF-8 filename on filesystems that count bytes.
        var name = ""
        for ch in safe.prefix(70) {
            if (name + String(ch)).utf8.count > 210 { break }
            name.append(ch)
        }
        return (name.isEmpty ? "知更助手文章" : name) + "." + format.fileExtension
    }
    static func make(_ request: ArticleExportRequest, format: ArticleExportFormat, options: ArticleExportOptions) throws -> Data {
        guard request.body.utf8.count <= 16_000_000 else { throw ArticleExportFailure.tooLarge }
        let data = try model(request,options:options)
        switch format {
        case .markdown: return Data(markdown(data).utf8)
        case .word: return try word(data)
        }
    }
    private static func clean(_ text:String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter {
            let c = $0.value
            return c == 9 || c == 10 || c == 13 || (c >= 32 && c != 0xfffe && c != 0xffff)
        }))
    }
    private static func xml(_ value:String) -> String {
        clean(value).replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;")
            .replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
            .replacingOccurrences(of:"'",with:"&apos;")
    }
    private static func source(_ issue:Issue) -> String {
        if issue.source.isCollection { return issue.source.name + " " + issue.label }
        return "《" + issue.source.name.trimmingCharacters(in:CharacterSet(charactersIn:"《》")) + "》" + issue.label
    }
    private static func safeURL(_ value:String) -> String? {
        guard !value.contains(where:\.isWhitespace), value.rangeOfCharacter(from:CharacterSet(charactersIn:"<>\"'")) == nil,
              let address = URLComponents(string:value), ["http","https"].contains(address.scheme?.lowercased() ?? ""),
              address.host?.isEmpty == false, address.user == nil, address.password == nil else { return nil }
        return value
    }
    private static func heading(_ block:Paragraph, text:String) -> Int {
        let short = text.count <= 72 && text.range(of:#"[。！？；\n]"#,options:.regularExpression) == nil
        guard block.heading || short else { return 0 }
        let cn = "[一二三四五六七八九十百零〇两]+"
        if text.range(of:"^(?:\(cn)[、．.]|第\(cn)[章节部分])",options:.regularExpression) != nil { return 1 }
        if text.range(of:"^[（(]\(cn)[）)]",options:.regularExpression) != nil { return 2 }
        if text.range(of:#"^[0-9０-９]{1,3}[.．、](?![0-9０-９])"#,options:.regularExpression) != nil { return 3 }
        if text.range(of:#"^[（(][0-9０-９]{1,3}[）)]"#,options:.regularExpression) != nil { return 4 }
        return block.heading ? (block.secondary ? 2 : 1) : 0
    }
    private static func model(_ request:ArticleExportRequest, options:ArticleExportOptions) throws -> Model {
        let parsed = Paragraph.parse(request.body,article:request.article)
        let plain = parsed.map { $0.text.replacingOccurrences(of:"**",with:"") }
        // Preserve paragraph indices used in annotations. Images, credits that
        // belong to photos, and repeated appendix captions immediately after
        // images must not be exported as article prose.
        var omitted = Set<Int>()
        var followsImage = false
        for i in parsed.indices {
            let block = parsed[i], text = plain[i]
            if block.image != nil || block.caption {
                omitted.insert(i); followsImage = true; continue
            }
            let extraCaption = followsImage && text.count <= 400 && !block.heading &&
                (text.range(of:#"^(?:图为|图中|图[：:注]|图片(?:说明|来源|[：:])|图源[：:]|摄影[：:]|图\s*[0-9一二三四五六七八九十]+[：:、.．\s])|(?:供图|提供|制图|摄影|摄)[。）)]?$"#,options:.regularExpression) != nil ||
                    (block.centered && text.count <= 200 && block.strongRanges.isEmpty))
            if extraCaption { omitted.insert(i); continue }
            followsImage = false
            if (i == 0 && text == request.article.t + "※") || text.isEmpty {
                omitted.insert(i)
            }
        }
        guard parsed.indices.contains(where:{!omitted.contains($0)}) else { throw ArticleExportFailure.noBody }
        let notes = request.notes.filter {
            $0.entry.source == request.issue.source && $0.entry.article.u == request.article.u &&
                !$0.quote.isEmpty && ((options.marks && $0.unlined != true) || (options.thoughts && !$0.note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty))
        }.sorted { ($0.paragraph,$0.offset,$0.id.uuidString) < ($1.paragraph,$1.offset,$1.id.uuidString) }
        var spans = [Span]()
        var anchors = [UUID:(Int,Int)]()
        var orphans = [Mark]()
        for note in notes {
            var found = note.displayed(in:parsed).compactMap { segment -> Span? in
                let i = segment.paragraph
                guard parsed.indices.contains(i), !omitted.contains(i),
                      let range = parsed[i].visibleRange(segment,in:plain[i]),range.length > 0,
                      Range(range,in:plain[i]) != nil else { return nil }
                return Span(note:note,paragraph:i,range:range)
            }
            if found.isEmpty {
                // If the original location moved, only re-anchor a unique exact
                // quote. Repeated quotes are retained in the unlocated section.
                var hits = [Span]()
                for i in parsed.indices where !omitted.contains(i) {
                    let row = plain[i] as NSString
                    let range = row.range(of:note.quote)
                    if range.location != NSNotFound,range.length > 0,Range(range,in:plain[i]) != nil {
                        if row.range(of:note.quote,options:.backwards).location != range.location {
                            hits = []; break
                        }
                        hits.append(Span(note:note,paragraph:i,range:range))
                        if hits.count > 1 { break }
                    }
                }
                if hits.count == 1 { found = hits }
            }
            if found.isEmpty { orphans.append(note); continue }
            spans += found
            if let last = found.max(by:{($0.paragraph,NSMaxRange($0.range)) < ($1.paragraph,NSMaxRange($1.range))}) {
                anchors[note.id] = (last.paragraph,NSMaxRange(last.range))
            }
        }
        var result = [Block]()
        for i in parsed.indices where !omitted.contains(i) {
            let row = plain[i], original = parsed[i], ns = row as NSString
            let ranges = spans.filter { $0.paragraph == i }
            let strong = original.strongRanges.filter { $0.length > 0 && NSMaxRange($0) <= ns.length && Range($0,in:row) != nil }
            let boundaries = Set([0,ns.length] + ranges.flatMap{[$0.range.location,NSMaxRange($0.range)]} + strong.flatMap{[$0.location,NSMaxRange($0)]}).sorted()
            var segments = [Segment]()
            for pair in zip(boundaries,boundaries.dropFirst()) where pair.1 > pair.0 {
                let range = NSRange(location:pair.0,length:pair.1-pair.0)
                let colored = ranges.first {
                    options.marks && $0.note.unlined != true && $0.range.location <= pair.0 && NSMaxRange($0.range) >= pair.1
                }
                let ideas = notes.filter { n in
                    guard options.thoughts,!n.note.isEmpty,let anchor = anchors[n.id] else { return false }
                    return anchor.0 == i && anchor.1 == pair.1
                }.map(\.id)
                let bold = strong.contains { $0.location <= pair.0 && NSMaxRange($0) >= pair.1 }
                segments.append(Segment(text:ns.substring(with:range),bold:bold,color:colored?.note.color,ideas:ideas))
            }
            let level = heading(original,text:row)
            let alignment: String
            if original.centered { alignment = "center" }
            else if original.alignment == .right { alignment = "right" }
            else if level > 0 || original.alignment == .left { alignment = "left" }
            else { alignment = "both" }
            let indent = level > 0 || alignment == "both"
            result.append(Block(segments:segments,alignment:alignment,level:level,indent:indent))
        }
        return Model(source:source(request.issue),title:request.article.t,intro:request.article.intro ?? "",subtitle:request.article.subtitle ?? "",
                     author:request.article.author,url:safeURL(request.article.u),blocks:result,notes:notes,orphans:orphans,options:options)
    }
    private static func mdEscape(_ text:String) -> String {
        clean(text).reduce(into:"") { output,ch in
            switch ch {
            case "&": output += "&amp;"
            case "<": output += "&lt;"
            case ">": output += "&gt;"
            default:
                if "\\*_[]".contains(ch) || ch == "#" || ch == "~" || ch == "|" || ch.unicodeScalars.first?.value == 96 {
                    output += "\\"
                }
                output.append(ch)
            }
        }
    }
    private static func md(_ segment:Segment) -> String {
        var text = mdEscape(segment.text)
        if let color = segment.color {
            let swatch = marker(color)
            text = "<mark style=\"background-color:#\(swatch.fill);color:#\(swatch.ink)\">\(text)</mark>"
        }
        return segment.bold ? "**" + text + "**" : text
    }
    private static func mdNote(_ note:Mark,thoughts:Bool,marks:Bool) -> String {
        let excerpt = md(Segment(text:note.quote,bold:false,color:marks && note.unlined != true ? note.color:nil,ideas:[])).replacingOccurrences(of:"\n",with:"\n> ")
        if thoughts && !note.note.isEmpty {
            return "> **原文摘录：** " + excerpt + "\n>\n> **想法：** " + mdEscape(note.note).replacingOccurrences(of:"\n",with:"\n> ")
        }
        return "> " + excerpt
    }
    private static func markdown(_ data:Model) -> String {
        var lines = [mdEscape(data.source)]
        if !data.intro.isEmpty { lines.append(mdEscape(data.intro)) }
        lines.append("# "+mdEscape(data.title))
        if !data.subtitle.isEmpty { lines.append(mdEscape(data.subtitle)) }
        if !data.author.isEmpty { lines.append(mdEscape(data.author)) }
        let notes = Dictionary(data.notes.map { ($0.id,$0) },uniquingKeysWith:{ first,_ in first })
        var used = Set<UUID>()
        for block in data.blocks {
            let prefix = block.level > 0 ? String(repeating:"#",count:min(6,block.level+1)) + " " : ""
            lines.append(prefix+block.segments.map(md).joined())
            for id in block.segments.flatMap(\.ideas) where used.insert(id).inserted {
                if let note = notes[id] { lines.append(mdNote(note,thoughts:data.options.thoughts,marks:data.options.marks)) }
            }
        }
        if !data.orphans.isEmpty {
            lines.append("## 未定位的阅读标注")
            lines += data.orphans.map { mdNote($0,thoughts:data.options.thoughts,marks:data.options.marks) }
        }
        lines += ["---",copyright,layoutNotice]
        if let url = data.url { lines.append("官网原文：<"+url+">") }
        return lines.joined(separator:"\n\n")+"\n"
    }

    private static let namespace = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    private static let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let packageRel = "http://schemas.openxmlformats.org/package/2006/relationships"
    private static let prefix = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
    private static func run(_ text:String,font:String=bodyFont,size:Int=32,bold:Bool=false,color:Int?=nil,latin:String=latinFont) -> String {
        let swatch = color.map(marker)
        var style = "<w:rPr><w:rFonts w:ascii=\"\(xml(latin))\" w:hAnsi=\"\(xml(latin))\" w:eastAsia=\"\(xml(font))\" w:cs=\"\(xml(latin))\" w:hint=\"eastAsia\"/>"
        if bold { style += "<w:b/>" }
        if let swatch { style += "<w:color w:val=\"\(swatch.ink)\"/>" }
        style += "<w:sz w:val=\"\(size)\"/><w:szCs w:val=\"\(size)\"/>"
        if let swatch { style += "<w:highlight w:val=\"\(swatch.native)\"/><w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"\(swatch.fill)\"/>" }
        style += "<w:lang w:val=\"en-US\" w:eastAsia=\"zh-CN\"/></w:rPr>"
        let value = clean(text).replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
        let body = value.components(separatedBy:"\n").map { line in
            line.components(separatedBy:"\t").map {"<w:t xml:space=\"preserve\">\(xml($0))</w:t>"}.joined(separator:"<w:tab/>")
        }.joined(separator:"<w:br/>")
        return "<w:r>\(style)\(body)</w:r>"
    }
    private static func props(align:String="both",indent:Bool=false,line:Int=560,before:Int=0,after:Int=0,keep:Bool=false,level:Int=0) -> String {
        let style = level > 0 ? "<w:pStyle w:val=\"Heading\(level)\"/>" : ""
        let keepXML = keep ? "<w:keepNext/><w:keepLines/>" : ""
        let indentation = indent ? "<w:ind w:firstLine=\"640\" w:firstLineChars=\"200\"/>" : "<w:ind w:firstLine=\"0\" w:firstLineChars=\"0\"/>"
        let outline = level > 0 ? "<w:outlineLvl w:val=\"\(level-1)\"/>" : ""
        return style+keepXML+"<w:widowControl/><w:kinsoku w:val=\"true\"/><w:spacing w:before=\"\(before)\" w:after=\"\(after)\" w:line=\"\(line)\" w:lineRule=\"exact\"/>"+indentation+"<w:jc w:val=\"\(align)\"/>"+outline
    }
    private static func para(_ runs:String,align:String="both",indent:Bool=false,line:Int=560,before:Int=0,after:Int=0,keep:Bool=false,level:Int=0) -> String {
        "<w:p><w:pPr>"+props(align:align,indent:indent,line:line,before:before,after:after,keep:keep,level:level)+"</w:pPr>"+runs+"</w:p>"
    }
    private static func headingFont(_ level:Int) -> String {
        level == 1 ? heiFont : level == 2 ? kaiFont : bodyFont
    }
    private static func word(_ data:Model) throws -> Data {
        let notes = Dictionary(data.notes.map{($0.id,$0)},uniquingKeysWith:{ first,_ in first })
        var body = para(run(data.source,size:24),align:"left",line:360,after:160,keep:true)
        if !data.intro.isEmpty { body += para(run(data.intro,font:kaiFont),align:"center",after:100,keep:true) }
        body += para(run(data.title,font:titleFont,size:44),align:"center",line:700,after:160,keep:true)
        if !data.subtitle.isEmpty { body += para(run(data.subtitle,font:titleFont,size:36),align:"center",after:100,keep:true) }
        if !data.author.isEmpty { body += para(run(data.author,font:kaiFont),align:"center",after:160,keep:true) }
        var footnotes = [String](), used = Set<UUID>()
        for block in data.blocks {
            var runs = ""
            var trimming = block.indent
            for segment in block.segments {
                var text = segment.text
                if trimming {
                    text = text.replacingOccurrences(of:#"^[  　\t]+"#,with:"",options:.regularExpression)
                    if !text.isEmpty { trimming = false }
                }
                if !text.isEmpty { runs += run(text,font:block.level > 0 ? headingFont(block.level) : bodyFont,bold:block.level > 0 ? block.level == 3 : segment.bold,color:segment.color) }
                for id in segment.ideas where used.insert(id).inserted {
                    guard let note = notes[id] else { continue }
                    let number = footnotes.count+1
                    let ref = "<w:r><w:rPr><w:rStyle w:val=\"FootnoteReference\"/></w:rPr><w:footnoteRef/></w:r>"
                    let quote = para(ref+run(" 原文摘录：「"+note.quote+"」",font:songFont,size:24),align:"left",line:360,before:60)
                    let thought = para(run("想法："+note.note,font:songFont,size:24),align:"left",line:360,after:80)
                    footnotes.append("<w:footnote w:id=\"\(number)\">"+quote+thought+"</w:footnote>")
                    runs += "<w:r><w:rPr><w:rStyle w:val=\"FootnoteReference\"/></w:rPr><w:footnoteReference w:id=\"\(number)\"/></w:r>"
                }
            }
            body += para(runs,align:block.alignment,indent:block.indent,keep:block.level > 0,level:block.level)
        }
        if !data.orphans.isEmpty {
            body += para(run("未定位的阅读标注",font:heiFont),align:"left",before:240,keep:true)
            for n in data.orphans {
                body += para(run("原文摘录："+n.quote,font:kaiFont,color:data.options.marks && n.unlined != true ? n.color:nil),align:"left")
                if data.options.thoughts && !n.note.isEmpty { body += para(run("想法："+n.note),align:"left",after:160) }
            }
        }
        body += para(run(copyright,font:songFont,size:24),align:"left",line:360,before:260,keep:true)
        body += para(run(layoutNotice,font:songFont,size:24),align:"left",line:360,keep:data.url != nil)
        var relationships = "<Relationship Id=\"rIdStyles\" Type=\"\(rel)/styles\" Target=\"styles.xml\"/><Relationship Id=\"rIdFooter\" Type=\"\(rel)/footer\" Target=\"footer1.xml\"/>"
        if let url = data.url {
            relationships += "<Relationship Id=\"rIdOriginal\" Type=\"\(rel)/hyperlink\" Target=\"\(xml(url))\" TargetMode=\"External\"/>"
            body += para(run("官网原文：",font:songFont,size:24)+"<w:hyperlink r:id=\"rIdOriginal\">"+run(url,font:songFont,size:24)+"</w:hyperlink>",align:"left",line:360)
        }
        if !footnotes.isEmpty { relationships += "<Relationship Id=\"rIdFootnotes\" Type=\"\(rel)/footnotes\" Target=\"footnotes.xml\"/>" }
        let section = "<w:sectPr><w:footerReference w:type=\"default\" r:id=\"rIdFooter\"/><w:footnotePr><w:pos w:val=\"pageBottom\"/><w:numFmt w:val=\"decimal\"/><w:numRestart w:val=\"continuous\"/></w:footnotePr><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"2211\" w:right=\"1531\" w:bottom=\"1871\" w:left=\"1531\" w:header=\"850\" w:footer=\"850\" w:gutter=\"0\"/></w:sectPr>"
        let doc = prefix+"<w:document xmlns:w=\"\(namespace)\" xmlns:r=\"\(rel)\"><w:body>"+body+section+"</w:body></w:document>"
        let footer = prefix+"<w:ftr xmlns:w=\"\(namespace)\">"+para("<w:fldSimple w:instr=\" PAGE \">"+run("1",font:songFont,size:24,latin:songFont)+"</w:fldSimple>",align:"center",line:360)+"</w:ftr>"
        var styles = prefix+"<w:styles xmlns:w=\"\(namespace)\"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:eastAsia=\"\(bodyFont)\"/><w:sz w:val=\"32\"/></w:rPr></w:rPrDefault></w:docDefaults><w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/></w:style>"
        for level in 1...4 {
            styles += "<w:style w:type=\"paragraph\" w:styleId=\"Heading\(level)\"><w:name w:val=\"heading \(level)\"/><w:basedOn w:val=\"Normal\"/><w:next w:val=\"Normal\"/><w:qFormat/><w:pPr><w:keepNext/><w:outlineLvl w:val=\"\(level-1)\"/></w:pPr><w:rPr><w:rFonts w:eastAsia=\"\(headingFont(level))\"/><w:sz w:val=\"32\"/></w:rPr></w:style>"
        }
        styles += "<w:style w:type=\"character\" w:styleId=\"FootnoteReference\"><w:name w:val=\"footnote reference\"/><w:rPr><w:sz w:val=\"24\"/><w:vertAlign w:val=\"superscript\"/></w:rPr></w:style></w:styles>"
        let typeBase = "application/vnd.openxmlformats-officedocument.wordprocessingml."
        var types = prefix+"<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"\(typeBase)document.main+xml\"/><Override PartName=\"/word/styles.xml\" ContentType=\"\(typeBase)styles+xml\"/><Override PartName=\"/word/footer1.xml\" ContentType=\"\(typeBase)footer+xml\"/>"
        if !footnotes.isEmpty { types += "<Override PartName=\"/word/footnotes.xml\" ContentType=\"\(typeBase)footnotes+xml\"/>" }
        types += "</Types>"
        var files = [
            ("[Content_Types].xml",types),
            ("_rels/.rels",prefix+"<Relationships xmlns=\"\(packageRel)\"><Relationship Id=\"rId1\" Type=\"\(rel)/officeDocument\" Target=\"word/document.xml\"/></Relationships>"),
            ("word/document.xml",doc),("word/styles.xml",styles),("word/footer1.xml",footer),
            ("word/_rels/document.xml.rels",prefix+"<Relationships xmlns=\"\(packageRel)\">"+relationships+"</Relationships>")
        ]
        if !footnotes.isEmpty {
            files.append(("word/footnotes.xml",prefix+"<w:footnotes xmlns:w=\"\(namespace)\"><w:footnote w:type=\"separator\" w:id=\"-1\"><w:p><w:r><w:separator/></w:r></w:p></w:footnote><w:footnote w:type=\"continuationSeparator\" w:id=\"0\"><w:p><w:r><w:continuationSeparator/></w:r></w:p></w:footnote>"+footnotes.joined()+"</w:footnotes>"))
        }
        return try storedZip(files)
    }
    // A small stored ZIP writer, using only Foundation. No network, no
    // third-party dependencies and no compression/native SDK availability.
    private static let crcTable: [UInt32] = (0..<256).map { n in
        var value = UInt32(n)
        for _ in 0..<8 { value = (value >> 1) ^ (value & 1 == 1 ? 0xedb88320 : 0) }
        return value
    }
    private static func crc(_ data:Data) -> UInt32 {
        var value: UInt32 = 0xffffffff
        for byte in data { value = (value >> 8) ^ crcTable[Int((value ^ UInt32(byte)) & 255)] }
        return value ^ 0xffffffff
    }
    private static func append16(_ value:UInt16,to out:inout Data) {
        out.append(UInt8(truncatingIfNeeded:value)); out.append(UInt8(truncatingIfNeeded:value >> 8))
    }
    private static func append32(_ value:UInt32,to out:inout Data) {
        append16(UInt16(truncatingIfNeeded:value),to:&out); append16(UInt16(truncatingIfNeeded:value >> 16),to:&out)
    }
    private static func storedZip(_ files:[(String,String)]) throws -> Data {
        var out = Data(), directory = Data()
        for (path,content) in files {
            let name = Data(path.utf8), data = Data(content.utf8)
            guard out.count <= 64_000_000, data.count <= 64_000_000 else { throw ArticleExportFailure.tooLarge }
            let offset = UInt32(out.count), size = UInt32(data.count), checksum = crc(data), nameCount = UInt16(name.count)
            append32(0x04034b50,to:&out)
            for value in [UInt16(20),0x0800,0,0,33] { append16(value,to:&out) }
            for value in [checksum,size,size] { append32(value,to:&out) }
            append16(nameCount,to:&out); append16(0,to:&out); out.append(name); out.append(data)
            append32(0x02014b50,to:&directory)
            for value in [UInt16(20),20,0x0800,0,0,33] { append16(value,to:&directory) }
            for value in [checksum,size,size] { append32(value,to:&directory) }
            for value in [nameCount,0,0,0,0] { append16(value,to:&directory) }
            append32(0,to:&directory); append32(offset,to:&directory); directory.append(name)
        }
        let offset = UInt32(out.count), size = UInt32(directory.count), count = UInt16(files.count)
        out.append(directory); append32(0x06054b50,to:&out)
        for value in [UInt16(0),0,count,count] { append16(value,to:&out) }
        append32(size,to:&out); append32(offset,to:&out); append16(0,to:&out)
        return out
    }
}
