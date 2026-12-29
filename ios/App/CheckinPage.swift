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
    private func color(_ hex:Int)->Color { Color(uiColor:Palette.rgb(hex)) }
    private var ink:Color { paper == 2 || paper == 3 ? color(0xfff5e8):color(0x242624) }
    private var muted:Color { paper == 2 ? color(0xd1d9e5):paper == 3 ? color(0xffe5d4):color(0x656860) }
    private var accent:Color { paper == 2 ? color(0xefd09f):paper == 3 ? .white:color(0xa64039) }
    private func duration(_ seconds:Int)->String { seconds>=60 ? "\(seconds/60)分":"\(seconds)秒" }
    private var counts:[(String,String)] { [("文章","\(summary.articles)篇"),("阅读",duration(summary.readSeconds)),("听读",duration(summary.listenSeconds))] }
    private var header:some View {
        HStack {
            Text(summary.date.replacingOccurrences(of:"-",with:".")).font(.system(size:12,weight:.medium)).monospacedDigit().foregroundStyle(muted)
            Spacer()
            Label(summary.active ? "已打卡":"未打卡",systemImage:summary.active ? "checkmark.circle.fill":"circle").font(.system(size:12,weight:.semibold)).foregroundStyle(accent)
        }
    }
    private var code:some View {
        Image("CheckinCode").resizable().interpolation(.high).scaledToFit().padding(10)
            .frame(width:74,height:74).background(.white,in:Circle()).clipShape(Circle()).overlay { Circle().strokeBorder(.white.opacity(0.7),lineWidth:1) }
    }
    private var footer:some View {
        HStack(alignment:.center) {
            VStack(alignment:.leading,spacing:5) {
                Text("知更助手").font(.system(size:15,weight:.bold))
                Text("党报党刊阅读器").font(.system(size:11)).foregroundStyle(muted)
            }
            Spacer()
            code
        }
    }
    private var week:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Text("近7日").font(.subheadline.weight(.semibold))
                Spacer(); Text("\(summary.week.filter(\.active).count)/7").font(.headline.monospacedDigit())
            }
            HStack(spacing:3) {
                ForEach(summary.week) { day in
                    VStack(spacing:6) {
                        Image(systemName:day.active ? "checkmark.circle.fill":"circle")
                            .font(.system(size:24,weight:.regular)).foregroundStyle(day.active ? ink:muted.opacity(0.45))
                        Text(String(day.date.suffix(5)).replacingOccurrences(of:"-",with:".")).font(.system(size:9)).monospacedDigit().foregroundStyle(muted)
                    }.frame(maxWidth:.infinity)
                }
            }
        }
    }
    private var quote:some View {
        Group {
            if let mark {
                VStack(alignment:.leading,spacing:10) {
                    Text(mark.quote).font(.system(size:mark.quote.count > 220 ? 13:mark.quote.count > 100 ? 15:18,weight:.medium))
                        .lineSpacing(4).fixedSize(horizontal:false,vertical:true)
                    Text(mark.entry.article.t+" · "+mark.entry.subtitle).font(.system(size:11)).foregroundStyle(muted).lineLimit(3)
                }
            } else { week }
        }
    }
    private var streak:some View {
        HStack(alignment:.firstTextBaseline,spacing:5) {
            Text(String(summary.streak)).font(.system(size:paper == 0 ? 55:paper == 3 ? 80:112,weight:.bold)).minimumScaleFactor(0.45).monospacedDigit().lineLimit(1)
            Text("天").font(.system(size:paper == 0 ? 14:24,weight:.medium))
        }.foregroundStyle(accent)
    }
    private func metric(_ i:Int)->some View {
        VStack(alignment:.leading,spacing:5) {
            Text(counts[i].1).font(.system(size:24,weight:.semibold)).minimumScaleFactor(0.5).lineLimit(1).monospacedDigit()
            Text(counts[i].0).font(.system(size:11)).foregroundStyle(muted)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var folder:some View {
        VStack(spacing:16) {
            HStack(alignment:.bottom) {
                VStack(alignment:.leading,spacing:0) {
                    HStack(spacing:6) { Text("阅读"); Circle().fill(color(0xf5b845)).frame(width:20,height:20) }
                    Text("打卡")
                }.font(.system(size:31,weight:.semibold))
                Spacer()
                VStack(alignment:.trailing,spacing:0) { streak; Text("连续阅读").font(.system(size:11)).foregroundStyle(muted) }
            }
            VStack(spacing:-8) {
                HStack(spacing:5) {
                    ForEach(0..<3) { i in
                        HStack(spacing:3) {
                            Text(counts[i].0).font(.system(size:11,weight:.semibold))
                            Spacer(minLength:1)
                            Text(counts[i].1).font(.system(size:16,weight:.bold)).minimumScaleFactor(0.55).lineLimit(1)
                        }.padding(9).frame(maxWidth:.infinity,minHeight:42,alignment:.topLeading)
                          .background(color([0xe9795f,0x9dbb91,0x9aafe5][i]),in:RoundedRectangle(cornerRadius:9))
                    }
                }
                quote.padding(16).frame(maxWidth:.infinity,minHeight:170,alignment:.topLeading)
                    .background { RoundedRectangle(cornerRadius:18).fill(.linearGradient(colors:[color(0xb3cc9e),color(0xc1cbea),color(0xf3bea5)],startPoint:.topLeading,endPoint:.bottomTrailing)) }
                    .overlay { RoundedRectangle(cornerRadius:18).strokeBorder(.white.opacity(0.85),lineWidth:1) }
            }
        }
    }
    private var normal:some View {
        VStack(spacing:16) {
            if paper == 3 {
                HStack(alignment:.center) { streak; Spacer(); Text("连续阅读").font(.title3.weight(.semibold)) }
            } else {
                VStack(spacing:6) { Text("连续阅读").font(.system(size:15)).foregroundStyle(muted); streak }
                    .frame(maxWidth:.infinity,minHeight:150)
            }
            HStack(spacing:12) {
                ForEach(0..<3) { i in
                    metric(i).padding(paper == 3 ? 10:0)
                        .background(paper == 3 ? Color.white.opacity(0.14):.clear,in:RoundedRectangle(cornerRadius:12))
                }
            }
            if paper == 3 || mark != nil { quote.padding(12).frame(maxWidth:.infinity,alignment:.leading)
                .background(paper == 3 ? Color.white.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:13)) }
        }
    }
    private var card:some View {
        VStack(alignment:.leading,spacing:22) {
            header
            if paper == 0 { folder } else { normal }
            Spacer(minLength:12)
            Rectangle().fill(ink.opacity(0.2)).frame(height:0.8)
            footer
        }.foregroundStyle(ink).padding(23).frame(minHeight:480,alignment:.topLeading)
         .background {
            if paper == 0 {
                color(0xeeede8)
            } else if paper == 1 || paper == 2 {
                ZStack { color(paper == 1 ? 0xf4f0e6:0x23354e); Image("ReaderPaperGrain").resizable(resizingMode:.tile).blendMode(.softLight).opacity(0.26) }
            } else {
                RoundedRectangle(cornerRadius:17).fill(.linearGradient(colors:[color(0xd85e43),color(0xba3829),color(0x9f2d21)],startPoint:.topLeading,endPoint:.bottomTrailing))
                    .overlay { RoundedRectangle(cornerRadius:17).strokeBorder(color(0xffe3dc),lineWidth:1.2) }
                    .padding(8).background(color(0xffedda))
            }
         }
    }
    var body: some View {
        ScrollView {
            VStack(spacing:16) {
                Picker("样式",selection:$paper) {
                    Text("彩色").tag(0); Text("纸白").tag(1); Text("靛蓝").tag(2); Text("朱红").tag(3)
                }.pickerStyle(.segmented)
                Button { choosing = true } label: {
                    HStack {
                        Text("附加标注").foregroundStyle(.primary)
                        Spacer()
                        Text(mark == nil ? "不添加":"已选标注").foregroundStyle(.secondary)
                        Image(systemName:"chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }.padding(14).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:15))
                }.buttonStyle(.plain)
                Group { if let rendered { Image(uiImage:rendered).resizable().scaledToFit() } else { card } }.clipShape(RoundedRectangle(cornerRadius:18)).shadow(color:.black.opacity(0.08),radius:9,y:4)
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
