import SwiftUI
import Photos

struct ReadingCheckinPage: View {
    let summary: CheckinSummary
    @EnvironmentObject private var store: Personal
    @State private var selected: UUID?
    @State private var choosing = false
    @State private var paper = 0
    @State private var rendered: UIImage?
    @State private var saving = false
    @State private var saveStatus = ""
    @State private var renderedKey = ""
    private var renderKey: String { "\(paper)-\(selected?.uuidString ?? "")-\(mark?.quote.hashValue ?? 0)" }
    private var marks: [Mark] { CheckinSummary.highlights(store.records.notes) }
    private var mark: Mark? { marks.first { $0.id == selected } }
    private var color: Color { [Color(uiColor:Palette.rgb(0xf4f0e6)),Color(uiColor:Palette.rgb(0x263951)),Color(uiColor:Palette.rgb(0xb33b2e))][paper] }
    private var ink: Color { paper == 0 ? Color(uiColor:Palette.rgb(0x292725)) : Color.white }
    private var accent: Color { paper == 0 ? Color(uiColor:Palette.rgb(0xac3e34)) : Color(uiColor:Palette.rgb(0xffe3c9)) }
    private func duration(_ seconds:Int) -> String {
        seconds < 60 ? "\(seconds) 秒" : "\(seconds/60) 分"
    }
    private func metric(_ value:String,_ label:String) -> some View {
        VStack(alignment:.leading,spacing:7) {
            Text(value).font(.system(size:26,weight:.semibold)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(ink.opacity(0.72))
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var card: some View {
        VStack(alignment:.leading,spacing:24) {
            HStack {
                Text(summary.date.replacingOccurrences(of:"-",with:".")).font(.subheadline.monospacedDigit())
                Spacer()
                Label("已打卡",systemImage:"checkmark.circle.fill").font(.subheadline.weight(.medium)).foregroundStyle(accent)
            }
            VStack(alignment:.leading,spacing:1) {
                Text("连续阅读").font(.subheadline)
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text(String(summary.streak)).font(.system(size:88,weight:.bold,design:.rounded)).monospacedDigit().minimumScaleFactor(0.65)
                    Text("天").font(.title2.weight(.medium))
                }.foregroundStyle(accent)
            }
            Divider().overlay(ink.opacity(0.15))
            HStack(spacing:12) {
                metric("\(summary.articles) 篇","阅读文章")
                metric(duration(summary.readSeconds),"阅读")
                metric(duration(summary.listenSeconds),"听读")
            }
            if let mark {
                Divider().overlay(ink.opacity(0.15))
                VStack(alignment:.leading,spacing:12) {
                    Image(systemName:"quote.opening").foregroundStyle(accent).font(.title2)
                    Text(mark.quote.count > 240 ? String(mark.quote.prefix(240))+"…" : mark.quote)
                        .font(.system(size:18,design:.serif)).lineSpacing(6).fixedSize(horizontal:false,vertical:true)
                    Text(mark.entry.article.t + "\n" + mark.entry.subtitle)
                        .font(.caption).foregroundStyle(ink.opacity(0.75)).lineSpacing(3)
                }
            }
            Spacer(minLength:10)
            Divider().overlay(ink.opacity(0.15))
            VStack(alignment:.leading,spacing:4) {
                Text("知更助手").font(.headline)
                Text("党报党刊阅读器").font(.caption).foregroundStyle(ink.opacity(0.75))
            }
        }.foregroundStyle(ink).padding(26).frame(minHeight:450,alignment:.topLeading).background(color)
    }
    var body: some View {
        ScrollView {
            VStack(spacing:16) {
                Picker("样式",selection:$paper) {
                    Text("纸白").tag(0); Text("靛蓝").tag(1); Text("朱红").tag(2)
                }.pickerStyle(.segmented)
                Button { choosing = true } label: {
                    HStack {
                        Text("附加标注").foregroundStyle(.primary)
                        Spacer()
                        Text(mark == nil ? "不添加":"已选标注").foregroundStyle(.secondary)
                        Image(systemName:"chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }.padding(14).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:15))
                }.buttonStyle(.plain)
                card.clipShape(RoundedRectangle(cornerRadius:18)).shadow(color:.black.opacity(0.08),radius:9,y:4)
                if !saveStatus.isEmpty { Text(saveStatus).font(.caption).foregroundStyle(Color.detailText) }
            }.frame(maxWidth:440).padding()
        }.background(Color.pageBase)
            .safeAreaInset(edge:.bottom) { actions }
            .navigationTitle("阅读打卡").navigationBarTitleDisplayMode(.inline)
            .task(id:renderKey) { render() }
            .sheet(isPresented:$choosing) {
                NavigationStack {
                    List {
                        Button("不添加标注") { selected = nil; choosing = false }
                        ForEach(marks) { mark in
                            Button {
                                selected = mark.id; choosing = false
                            } label: {
                                VStack(alignment:.leading,spacing:6) {
                                    Text(mark.quote).foregroundStyle(.primary).lineLimit(3)
                                    Text(mark.entry.subtitle).font(.caption).foregroundStyle(.secondary)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }.buttonStyle(.plain)
                        }
                    }.navigationTitle("选择标注").navigationBarTitleDisplayMode(.inline)
                        .overlay { if marks.isEmpty { ContentUnavailableView("暂无标注",systemImage:"highlighter").allowsHitTesting(false) } }
                        .toolbar { ToolbarItem(placement:.cancellationAction) { Button("取消") { choosing = false } } }
                }
            }
    }
    @MainActor private func render() {
        if renderedKey != renderKey { saveStatus = "" }
        let renderer = ImageRenderer(content:card.frame(width:360).environment(\.colorScheme,.light).environment(\.dynamicTypeSize,.medium))
        renderer.scale = 3
        rendered = renderer.uiImage
        renderedKey = renderKey
        if rendered == nil { saveStatus = "图片生成失败，请切换样式重试。" }
    }
    private var shareImage:Image { Image(uiImage:rendered ?? UIImage(systemName:"photo") ?? UIImage()) }
    private var ready:Bool { rendered != nil && renderedKey == renderKey && !saving }
    private var actions:some View {
        HStack(spacing:12) {
            Button {
                if let rendered { Task { await save(rendered) } }
            } label: {
                Label("保存图片",systemImage:"square.and.arrow.down").frame(maxWidth:.infinity,minHeight:44)
            }.buttonStyle(.bordered).disabled(!ready)
                .accessibilityIdentifier("checkin-save")
            ShareLink(item:shareImage,preview:SharePreview("阅读打卡",image:shareImage)) {
                Label("分享",systemImage:"square.and.arrow.up").frame(maxWidth:.infinity,minHeight:44)
            }.buttonStyle(.borderedProminent).disabled(!ready).accessibilityIdentifier("checkin-share")
        }.padding(.horizontal,16).padding(.vertical,8).frame(maxWidth:440)
            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:25)).padding(.horizontal,12).padding(.bottom,4)
            .frame(maxWidth:.infinity)
    }
    @MainActor private func save(_ image:UIImage) async {
        guard ready else { return }
        saving=true
        defer { saving=false }
        saveStatus=""
        var authorization=PHPhotoLibrary.authorizationStatus(for:.addOnly)
        if authorization == .notDetermined { authorization=await PHPhotoLibrary.requestAuthorization(for:.addOnly) }
        guard authorization == .authorized || authorization == .limited else {
            saveStatus="未获得相册权限，可在系统设置中开启，或直接分享图片。"
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from:image)
            }
            saveStatus="已保存到照片"
        } catch { saveStatus="保存失败，请重试或直接分享。" }
    }
}
