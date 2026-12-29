import Foundation

// Pure logic smoke test; call from a main test file with a writable output directory.
func testArticleExports(_ output:URL) throws {
    let article = Article(h:.available,t:"正式/标题",u:"https://www.qstheory.cn/test?x=1&y=2",s:"测试",a:"测试作者",intro:nil,subtitle:"副标题",also:nil,y:2026,i:24)
    let issue = Issue(source:.qs,year:2026,number:24,count:1,articles:[article])
    let entry = Entry(source:.qs,article:article)
    let body = """
    一、研究任务
    甲乙**重点**丙丁。
    ![](https://example.org/p.png)
    图为测试图片。
    图注：第二个图注。
    保留正文 #标点。
    （二）后续
    """
    var mark = Mark(entry:entry,paragraph:1,offset:2,quote:"重点")
    mark.color=2;mark.note="私人想法"
    var thought = Mark(entry:entry,paragraph:5,offset:0,quote:"保留正文")
    thought.unlined=true;thought.note="无标注想法"
    var orphan = Mark(entry:entry,paragraph:99,offset:0,quote:"过去版本的内容")
    orphan.color=1
    let otherArticle = Article(h:nil,t:"其他",u:"https://www.qstheory.cn/other",s:nil,a:nil,intro:nil,subtitle:nil,also:nil,y:2026,i:24)
    var other = Mark(entry:Entry(source:.qs,article:otherArticle),paragraph:1,offset:2,quote:"重点")
    other.note="绝不能泄露"
    let request = ArticleExportRequest(issue:issue,article:article,body:body,notes:[mark,thought,orphan,other])
    let plain = try ArticleExporter.make(request,format:.markdown,options:.init())
    let text = String(decoding:plain,as:UTF8.self)
    precondition(text.contains("《求是》2026年第24期"))
    precondition(text.contains("重点") && text.contains("保留正文 \\#标点"))
    precondition(text.contains(article.u) && text.contains(ArticleExporter.copyright))
    precondition(!text.contains("测试图片") && !text.contains("第二个图注") && !text.contains(".png"))
    precondition(!text.contains("私人想法") && !text.contains("无标注想法") && !text.contains("过去版本的内容") && !text.contains("<mark"))
    let rich = try ArticleExporter.make(request,format:.markdown,options:.init(marks:true,thoughts:true))
    let richText = String(decoding:rich,as:UTF8.self)
    precondition(richText.contains("<mark") && richText.contains("私人想法") && richText.contains("无标注想法"))
    precondition(richText.contains("未定位的阅读标注") && richText.contains("过去版本的内容") && !richText.contains("绝不能泄露"))
    let word = try ArticleExporter.make(request,format:.word,options:.init(marks:true,thoughts:true))
    let blank = try ArticleExporter.make(request,format:.word,options:.init())
    precondition(word.starts(with:[0x50,0x4b,0x03,0x04]) && blank.starts(with:[0x50,0x4b,0x03,0x04]))
    precondition(ArticleExporter.fileName(article.t,format:.word) == "正式_标题.docx")
    try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
    try rich.write(to:output.appendingPathComponent("article.md"))
    try word.write(to:output.appendingPathComponent("article.docx"))
    try blank.write(to:output.appendingPathComponent("article-plain.docx"))
    print("Article export smoke: 9 assertions passed; DOCX fixtures written.")
}
