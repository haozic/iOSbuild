import SwiftUI
import UniformTypeIdentifiers

private extension ArticleExportFormat {
    var contentType: UTType {
        switch self {
        case .word: return UTType(filenameExtension:"docx") ?? UTType(importedAs:"org.openxmlformats.wordprocessingml.document")
        case .markdown: return UTType(filenameExtension:"md") ?? UTType(importedAs:"net.daringfireball.markdown")
        }
    }
}
private struct ArticleDocument: FileDocument {
    static var readableContentTypes:[UTType] { ArticleExportFormat.allCases.map(\.contentType) }
    let data:Data
    init(_ bytes:Data) { data = bytes }
    init(configuration:ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}
struct ArticleExportView: View {
    let request: ArticleExportRequest
    @Environment(\.dismiss) private var dismiss
    @State private var format:ArticleExportFormat = .word
    @State private var marks = false
    @State private var thoughts = false
    @State private var generating = false
    @State private var saving = false
    @State private var document:ArticleDocument?
    @State private var shareFile:URL?
    @State private var status = ""
    private var hasMarks:Bool { request.notes.contains { $0.unlined != true && !$0.quote.isEmpty } }
    private var hasThoughts:Bool { request.notes.contains { !$0.note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty } }
    private var fileName: String { ArticleExporter.fileName(request.article.t,format:format) }
    private struct ExportIdentity: Equatable {
        let format:ArticleExportFormat
        let marks:Bool
        let thoughts:Bool
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(request.article.t).font(.headline)
                    Text(request.issue.source.name+" · "+request.issue.label).font(.subheadline).foregroundStyle(.secondary)
                }
                Section("导出格式") {
                    Picker("格式",selection:$format) {
                        ForEach(ArticleExportFormat.allCases) { value in Text(value.rawValue).tag(value) }
                    }.pickerStyle(.segmented).disabled(generating)
                    Text(format == .word ? "A4 正式文档，含页码和原文链接" : "纯文本，可用于笔记整理和后续编辑").font(.caption).foregroundStyle(.secondary)
                }
                if hasMarks || hasThoughts {
                    Section("附加内容") {
                        if hasMarks { Toggle("标注",isOn:$marks).disabled(generating) }
                        if hasThoughts { Toggle("想法",isOn:$thoughts).disabled(generating) }
                    }
                }
                Section {
                    Button {
                        prepare()
                    } label: {
                        HStack {
                            Label(generating ? "正在生成…" : "导出 "+format.rawValue,systemImage:"square.and.arrow.up")
                            Spacer()
                            if generating { ProgressView() }
                        }
                    }.disabled(generating)
                    if let shareFile {
                        ShareLink(item:shareFile) {
                            Label("分享文件",systemImage:"person.crop.circle.badge.plus")
                        }
                    }
                    if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary) }
                } footer: { Text(ArticleExporter.layoutNotice) }
            }
            .navigationTitle("导出文章").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarTrailing) { Button("关闭") { dismiss() }.disabled(generating) }
            }
        }
        .fileExporter(isPresented:$saving,document:document,contentType:format.contentType,defaultFilename:fileName) { result in
            switch result {
            case .success: status = "文件已导出"
            case .failure: status = "未能保存，可重新导出或分享文件"
            }
        }
        .onChange(of:ExportIdentity(format:format,marks:marks,thoughts:thoughts)) { _,_ in
            document = nil; shareFile = nil; status = ""
        }
        .interactiveDismissDisabled(generating)
    }
    private func prepare() {
        let chosen = format, options = ArticleExportOptions(marks:hasMarks && marks,thoughts:hasThoughts && thoughts)
        let item = request, name = fileName
        generating = true; status = ""
        Task {
            do {
                let bytes = try await Task.detached(priority:.userInitiated) {
                    try ArticleExporter.make(item,format:chosen,options:options)
                }.value
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Zhigeng-export-"+UUID().uuidString,isDirectory:true)
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let url = folder.appendingPathComponent(name)
                try bytes.write(to:url,options:.atomic)
                document = ArticleDocument(bytes); shareFile = url
                saving = true
            } catch {
                status = error.localizedDescription
            }
            generating = false
        }
    }
}
