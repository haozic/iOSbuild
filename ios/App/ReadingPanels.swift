import SwiftUI

struct ReadingControls: View {
    var close:(() -> Void)? = nil
    var appScheme:ColorScheme? = nil
    @State private var more = false
    @State private var reset = false
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("font") private var font = ""
    @AppStorage("size") private var size = 19.0
    @AppStorage("readerDynamicType") private var dynamicType = true
    @AppStorage("spacing") private var spacing = 0.42
    @AppStorage("indent") private var indent = true
    @AppStorage("paper") private var paper = 4
    @AppStorage("margin") private var margin = 22
    @AppStorage("justified") private var justified = true
    @AppStorage("tracking") private var tracking = 1
    @AppStorage("mediumText") private var medium = false
    @AppStorage("redTitles") private var red = true
    @AppStorage("paragraphGap") private var gap = 1
    @AppStorage("keepAwake") private var awake = false
    @AppStorage("hideOnScroll") private var hide = true
    @Environment(\.colorScheme) private var scheme
    private var interfaceScheme:ColorScheme { appScheme ?? scheme }
    var body: some View {
        VStack(spacing:2) {
            if close != nil || more {
                HStack {
                    if more {
                        Button { more = false } label: {
                            Image(systemName:"chevron.left").frame(width:44,height:44)
                        }.accessibilityLabel("返回")
                    }
                    Text(more ? "更多排版":"排版").font(.headline)
                    Spacer()
                    if let close { ClosePanel(close:close) }
                }.frame(minHeight:44)
            }
            if more { details } else { quick }
        }.font(.subheadline).foregroundStyle(Color.readingInk(paper,interfaceScheme)).tint(Color.readingAccent(paper,interfaceScheme))
            .environment(\.colorScheme,ReaderPaperDesign.active(paper,systemDark:interfaceScheme == .dark).dark ? .dark : .light)
            .confirmationDialog("恢复默认排版？",isPresented:$reset,titleVisibility:.visible) {
                Button("恢复默认排版",role:.destructive) {
                    font = ""; size = 19; spacing = 0.42; margin = 22; indent = true; paper = 4
                    justified = true; tracking = 1; medium = false; red = true; gap = 1; dynamicType = true
                }
            }
    }
    private func options(_ title:String,_ labels:[String],_ selection:Binding<Int>) -> some View {
        HStack(spacing:16) {
            Text(title).fixedSize()
            Picker(title,selection:selection) {
                ForEach(labels.indices,id:\.self) { i in Text(labels[i]).tag(i) }
            }.pickerStyle(.segmented).labelsHidden()
        }.frame(minHeight:44)
    }
    private func choice(_ title:String,_ labels:[String],_ value:Binding<Bool>) -> some View {
        options(title,labels,Binding(get:{value.wrappedValue ? 1:0},set:{value.wrappedValue = $0 == 1}))
    }
    private func adjust(_ title:String,_ symbol:String,_ action:@escaping()->Void) -> some View {
        Button(action:action) {
            VStack(spacing:3) { Image(systemName:symbol).font(.system(size:20,weight:.regular)); Text(title).font(.caption2) }
                .frame(maxWidth:.infinity,minHeight:48).background(.quaternary,in:RoundedRectangle(cornerRadius:12))
        }.buttonStyle(.plain)
    }
    private var quick:some View {
        VStack(spacing:10) {
            swatches
            HStack(spacing:8) {
                adjust("边距＋","arrow.left.and.right") { margin=min(34,margin+2) }
                adjust("边距－","arrow.left.and.right") { margin=max(12,margin-2) }
                adjust("行距－","arrow.up.and.down") { spacing=max(0.20,spacing-0.06) }
                adjust("行距＋","arrow.up.and.down") { spacing=min(0.85,spacing+0.06) }
            }
            HStack(spacing:8) {
                Button { size=max(15,size-1) } label: { Text("A−").font(.title3).frame(maxWidth:.infinity,minHeight:48).background(.quaternary,in:RoundedRectangle(cornerRadius:12)) }.accessibilityLabel("减小字号")
                Button { size=min(30,size+1) } label: { Text("A+").font(.title3).frame(maxWidth:.infinity,minHeight:48).background(.quaternary,in:RoundedRectangle(cornerRadius:12)) }.accessibilityLabel("增大字号")
            }.buttonStyle(.plain)
            Menu {
                Picker("阅读字体",selection:$font) {
                    Text("系统默认").tag("")
                    ForEach(ReaderFont.all,id:\.id) { face in Text(face.name).tag(face.id) }
                }
            } label: {
                HStack {
                    Text("阅读字体"); Spacer()
                    Text(ReaderFont.all.first { $0.id == font }?.name ?? "系统默认").foregroundStyle(.secondary)
                    Image(systemName:"chevron.right").font(.caption)
                }.padding(11).frame(minHeight:46).background(.quaternary,in:RoundedRectangle(cornerRadius:12))
            }
            Button { more=true } label: {
                HStack { Text("更多排版"); Spacer(); Image(systemName:"chevron.right").font(.caption) }
                    .padding(11).frame(minHeight:46).background(.quaternary,in:RoundedRectangle(cornerRadius:12))
            }.buttonStyle(.plain)
        }
    }
    private var swatches:some View {
        HStack(spacing:0) {
            ForEach(ReaderPaperDesign.visible,id:\.self) { i in
                let design = ReaderPaperDesign.paper(i)
                let selected = ReaderPaperDesign.active(paper,systemDark:interfaceScheme == .dark).id == i
                Button {
                    paper = i
                    if !design.dark && interfaceScheme == .dark { appearance = 1 }
                } label: {
                    VStack(spacing:5) {
                        RoundedRectangle(cornerRadius:11).fill(Color(uiColor:Palette.rgb(design.base)))
                            .overlay {
                                if design.texture {
                                    Image("ReaderPaperGrain").resizable(resizingMode:.tile).blendMode(.softLight)
                                        .opacity(design.dark ? 0.34:0.22).clipShape(RoundedRectangle(cornerRadius:11))
                                }
                            }
                            .frame(width:34,height:34)
                            .overlay { RoundedRectangle(cornerRadius:11).stroke(Color.readingDetail(paper,interfaceScheme).opacity(selected ? 0.9:0.25),lineWidth:selected ? 2:1) }
                            .overlay { if selected { Image(systemName:"checkmark").font(.caption.bold()).foregroundStyle(design.dark ? Color.white : Color.black) } }
                        Text(design.name).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
                    }.frame(maxWidth:.infinity,minHeight:54)
                }.buttonStyle(.plain).accessibilityLabel(design.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
    private var details:some View {
        Group {
            choice("正文对齐",["左对齐","两端对齐"],$justified)
            Toggle("首行缩进两字",isOn:$indent).frame(minHeight:44)
            options("段落间距",["小","中","大"],$gap)
            options("字间距",["紧","标准","松"],$tracking)
            choice("正文字重",["常规","适中"],$medium)
            Toggle("跟随系统动态字号",isOn:$dynamicType).frame(minHeight:44)
            choice("一级标题",["正文色","朱红"],$red)
            Divider()
            Toggle("阅读时保持屏幕常亮",isOn:$awake).frame(minHeight:44)
            Toggle("上滑时隐藏工具栏",isOn:$hide).frame(minHeight:44)
            Button("恢复默认排版") { reset = true }.frame(minHeight:44)
        }
    }
}

struct ArticlePanel: View {
    let issue:Issue
    let articles:[Article]
    let index:Int
    let notes:[Mark]
    let select:(Int)->Void
    let jump:(Mark)->Void
    @State private var tab = 0
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:16) {
                Picker("目录",selection:$tab) {
                    Text(issue.source.isNewspaper ? "当日目录" : issue.source.isCollection ? "本月目录" : "本期目录").tag(0)
                    Text(notes.isEmpty ? "本篇笔记" : "本篇笔记 \(notes.count)").tag(1)
                }.pickerStyle(.segmented)
                ClosePanel { dismiss() }
            }.padding(.horizontal).padding(.top,16).padding(.bottom,8)
            if tab == 0 {
                HStack {
                    Text(issue.source.name + " · " + issue.label)
                    Spacer()
                    Text("\(index + 1) / \(articles.count)").monospacedDigit()
                }.font(.footnote).foregroundStyle(Color.detailText).padding(.horizontal,24).padding(.vertical,6)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:0) {
                            ForEach(articles.indices,id:\.self) { i in
                                let item = articles[i]
                                if !item.section.isEmpty && (i == 0 || item.section != articles[i-1].section) {
                                    Text(item.section).font(.subheadline.bold()).foregroundStyle(Color.detailText).padding(.leading,12).padding(.top,16).padding(.bottom,6)
                                }
                                Button { select(i) } label: {
                                    HStack(alignment:.firstTextBaseline) {
                                        Text(String(format:"%02d",i+1)).font(.caption.monospacedDigit()).foregroundStyle(Color.detailText)
                                        VStack(alignment:.leading,spacing:4) {
                                            Text(item.t).multilineTextAlignment(.leading).lineSpacing(4).fixedSize(horizontal:false,vertical:true)
                                            if !item.author.isEmpty { Text(item.author).font(.caption).foregroundStyle(Color.detailText) }
                                        }
                                        Spacer(minLength:0)
                                        if i == index { Image(systemName:"checkmark").font(.subheadline.weight(.semibold)) }
                                    }.padding(12).frame(minHeight:48).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                    .foregroundStyle(i == index ? Color.selectedInk : Color.pageText)
                                    .background(i == index ? Color.selectionFill : .clear,in:RoundedRectangle(cornerRadius:14))
                                    .accessibilityAddTraits(i == index ? .isSelected:[])
                                    .id(i)
                            }
                        }.padding(.horizontal).padding(.bottom)
                    }.task { await Task.yield(); proxy.scrollTo(index,anchor:.center) }
                }
            } else if notes.isEmpty {
                ContentUnavailableView("还没有笔记",systemImage:"pencil.line",description:Text("长按正文，划线或写想法。"))
            } else {
                List(notes) { note in
                    Button { jump(note) } label: { NotePreview(mark:note) }.buttonStyle(.plain)
                }.listStyle(.plain)
            }
        }.frame(maxHeight:.infinity,alignment:.top).presentationDetents([.fraction(0.68),.large]).presentationDragIndicator(.visible)
    }
}

struct ClosePanel: View {
    let close:()->Void
    var body: some View {
        Button(action:close) {
            Image(systemName:"xmark").font(.subheadline.bold()).foregroundStyle(Color.detailText)
                .frame(width:32,height:32).background(.quaternary,in:Circle()).frame(width:44,height:44)
        }.buttonStyle(.plain).accessibilityLabel("关闭")
    }
}

struct NotePreview: View {
    let mark:Mark
    var showThought:Bool? = nil
    private var thought:Bool { showThought ?? !mark.note.isEmpty }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Label(thought ? "想法":"标注",systemImage:thought ? "text.bubble":"highlighter")
                    .foregroundStyle(Color.selectedInk)
                Spacer()
                Text(mark.created,format:.dateTime.year().month().day()).foregroundStyle(Color.detailText)
            }.font(.caption)
            if thought && !mark.note.isEmpty { Text(mark.note).lineSpacing(5) }
            Text(mark.quote).font(thought ? .subheadline:.body).lineSpacing(4).lineLimit(3)
                .foregroundStyle(thought ? Color.secondary:Color.primary)
                .padding(.leading,12).overlay(alignment:.leading) { Capsule().fill(Ink.colors[Ink.colors.indices.contains(mark.color) ? mark.color:0]).frame(width:3) }
        }.padding(.vertical,6)
    }
}
