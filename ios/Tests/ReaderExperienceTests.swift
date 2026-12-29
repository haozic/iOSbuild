import Foundation

func verifyReaderExperience() throws {
    precondition(ReaderPaperDesign.visible == [0,4,2,3,6,5])
    precondition(ReaderPaperDesign.paper(1).base == 0xf3ebd8)
    precondition(ReaderPaperDesign.active(6,systemDark:true).id == 6)
    precondition(ReaderPaperDesign.active(6,systemDark:false).ink == 0xf3eddc)
    precondition(ReaderPaperDesign.active(0,systemDark:true).id == 5)
    precondition(ReaderPaperDesign.active(5,systemDark:false).dark)
    precondition(ReaderPaperDesign.active(3,systemDark:false).texture)
    precondition(ReaderPaperDesign.textSize(base:19,scale:1.45,followsSystem:false) == 19)
    precondition(ReaderPaperDesign.textSize(base:19,scale:2,followsSystem:true) == 38)
    precondition(ReaderPaperDesign.textSize(base:80,scale:9,followsSystem:true) == 66)
    let sample = [Paragraph(text:"前一段。"),Paragraph(image:URL(string:"https://example.org/figure.jpg")!),Paragraph(text:"第一句。第二句。第三句。"),Paragraph(text:"下一段。")]
    let lines = SpeechContext.lines(title:"文章标题",blocks:sample,paragraph:2,sentence:NSRange(location:4,length:4))
    precondition(lines.map(\.text) == ["前一段。","第一句。","第二句。","第三句。","下一段。"])
    precondition(lines.filter(\.active).count == 1 && lines.first(where:\.active)?.text == "第二句。")
    precondition(Set(lines.map(\.id)).count == 5)
    precondition(SpeechContext.lines(title:"文章标题",blocks:sample,paragraph:-1,sentence:NSRange(location:0,length:1)).first?.active == true)
    precondition(SpeechContext.lines(title:"文章标题",blocks:sample,paragraph:9,sentence:NSRange(location:0,length:1)).isEmpty)
    print("Reader experience: 15 checks passed")
}
func verifyManagedSources(_ data:Data) throws {
    let original=try JSONDecoder().decode(ManagedSourceManifest.self,from:data)
    let registry=ManagedSourceRegistry.shared
    precondition(registry.apply(original))
    var object=try JSONSerialization.jsonObject(with:data) as! [String:Any]
    var rows=object["sources"] as! [[String:Any]]
    let id="test-native-dynamic".replacingOccurrences(of:"-",with:"")
    rows.append(["id":id,"name":"测试刊物","kind":"newspaper","enabled":true,
        "platforms":["web":false,"mini":false,"ios":true],"adapter":"edition-v1","hosts":["example.org"],
        "root":"data/reader/sources/"+id,"catalog":"data/reader/sources/"+id+"/meta.json",
        "cover":"data/reader/sources/"+id+"/cover.svg","revision":["latest":[2026,1229],"version":"test1"]])
    object["sources"]=rows
    let changed=try JSONDecoder().decode(ManagedSourceManifest.self,from:JSONSerialization.data(withJSONObject:object))
    precondition(registry.apply(changed))
    let source=Publication(rawValue:id)!
    precondition(source.available && source.isNewspaper)
    precondition(Issue(source:source,year:2026,number:1229,count:1,articles:[]).label=="2026年12月29日")
    precondition(Issue(source:source,year:2026,number:1229,count:1,articles:[]).path=="data/reader/sources/"+id+"/issues/2026-1229.json")
    let encoded=try JSONEncoder().encode(Publication.qs)
    let reopened=try JSONDecoder().decode(Publication.self,from:encoded)
    precondition(reopened == .qs && String(decoding:encoded,as:UTF8.self)=="\"qs\"")
    rows[rows.count-1]["catalog"]="../private"
    object["sources"]=rows
    let unsafe=try JSONDecoder().decode(ManagedSourceManifest.self,from:JSONSerialization.data(withJSONObject:object))
    precondition(!registry.apply(unsafe) && source.available)
    precondition(registry.apply(original) && !source.available && source.isKnown)
    print("Dynamic source registry checks passed")
}
