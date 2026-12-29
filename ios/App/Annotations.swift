import SwiftUI
import CoreText

enum Ink {
    static let colors: [Color] = [.green, .orange, .blue, .pink]
    static let names = ["绿色","橙色","蓝色","粉色"]
}

struct NoteEditor: View {
    @State var mark: Mark
    @EnvironmentObject private var store: Personal
    @Environment(\.dismiss) private var dismiss
    @FocusState private var writing: Bool
    @State private var share = false
    @State private var confirm = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(mark.quote).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
                    if mark.unlined != true { HStack {
                        ForEach(Ink.colors.indices,id:\.self) { i in
                            Button { mark.color = i } label: {
                                Circle().fill(Ink.colors[i]).frame(width: 28,height: 28)
                                    .overlay { if i == mark.color { Image(systemName:"checkmark").foregroundStyle(.white) } }
                                    .frame(maxWidth:.infinity,minHeight:44)
                            }.buttonStyle(.plain).accessibilityLabel(Ink.names[i])
                        }
                    } }
                }
                Section("我的想法") {
                    TextEditor(text: $mark.note).focused($writing).frame(minHeight:110)
                }
                Button("预览分享卡片",systemImage:"square.and.arrow.up") { share = true }
                if store.records.notes.contains(where: { $0.id == mark.id }) {
                    Button(mark.unlined == true ? "删除想法" : "删除标注与想法",role:.destructive) { confirm = true }
                        .confirmationDialog("删除这条笔记？",isPresented:$confirm) {
                            Button("删除",role:.destructive) {
                                if store.delete(mark) { clearDraft(); dismiss() }
                            }
                        }
                }
            }.navigationTitle("笔记").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { clearDraft(); dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存") {
                        mark.note = mark.note.trimmingCharacters(in:.whitespacesAndNewlines)
                        if store.change({ $0.update(mark) }) { clearDraft(); dismiss() }
                    }.disabled(mark.unlined == true && mark.note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            }
            .sheet(isPresented:$share) { QuoteCard(mark:mark) }
            .onChange(of:mark.note) { _,_ in store.draft = mark }
            .onAppear { writing = !store.records.notes.contains { $0.id == mark.id } }
        }.presentationDetents([.medium,.large]).interactiveDismissDisabled()
    }
    private func clearDraft() { if store.draft?.id == mark.id { store.draft = nil } }
}

private func typeset(_ plain:String, block:Paragraph, face:String, size:CGFloat, spacing:CGFloat, indent:Bool,
                     justified:Bool, tracking:Int, medium:Bool, red:Bool, paper:Int) -> NSMutableAttributedString {
    let style = NSMutableParagraphStyle()
    switch block.alignment {
    case .center: style.alignment = .center
    case .right: style.alignment = .right
    case .left: style.alignment = .left
    case .justified: style.alignment = .justified
    case .automatic: style.alignment = justified && !block.heading ? .justified : .left
    }
    let points = size * (block.caption ? 0.84 : block.credit ? 0.79 : 1)
    let custom = UIFont(name:face,size:points)
    let font = custom ?? UIFont.systemFont(ofSize:points,weight:medium ? .medium : .regular)
    style.lineBreakStrategy = .standard
    style.lineSpacing = max(0,points * (1.23 + spacing) - font.lineHeight)
    let kern = CGFloat(tracking-1) * points * 0.035
    if indent && block.indents { style.firstLineHeadIndent = 2 * (points+kern) }
    let color = block.caption || block.credit ? Palette.detail(paper) :
        (red && block.primaryHeading ? Palette.heading(paper) : Palette.ink(paper))
    let content = NSMutableAttributedString(string:plain,attributes:[
        .font:font,.paragraphStyle:style,.foregroundColor:color,.kern:kern
    ])
    let all = NSRange(location:0,length:content.length)
    if custom != nil && medium { content.addAttribute(.strokeWidth,value:-1.0,range:all) }
    for range in block.heading ? [all] : block.strongRanges {
        if custom != nil { content.addAttribute(.strokeWidth,value:-2.0,range:range) }
        else { content.addAttribute(.font,value:UIFont.systemFont(ofSize:points,weight:.semibold),range:range) }
    }
    return content
}

struct TypographyPreview: UIViewRepresentable {
    @AppStorage("font") private var face = ""
    @AppStorage("size") private var baseSize = 19.0
    @AppStorage("readerDynamicType") private var dynamicType = true
    @ScaledMetric(relativeTo:.body) private var scale:CGFloat = 1
    private var size:CGFloat { CGFloat(ReaderPaperDesign.textSize(base:baseSize,scale:Double(scale),followsSystem:dynamicType)) }
    @AppStorage("spacing") private var spacing = 0.42
    @AppStorage("indent") private var indent = true
    @AppStorage("justified") private var justified = true
    @AppStorage("tracking") private var tracking = 1
    @AppStorage("mediumText") private var medium = false
    @AppStorage("redTitles") private var red = true
    @AppStorage("paper") private var paper = 4
    @AppStorage("margin") private var margin = 22
    @AppStorage("paragraphGap") private var gap = 1
    func makeUIView(context:Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        return label
    }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView:UILabel,context:Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        return uiView.sizeThatFits(CGSize(width:width,height:.greatestFiniteMagnitude))
    }
    func updateUIView(_ label:UILabel,context:Context) {
        let sample = NSMutableAttributedString(string:"")
        for (i,line) in ["一、读书之法\n","读书之法，在循序而渐进，熟读而精思。"].enumerated() {
            let part = typeset(line,block:Paragraph(heading:i == 0),face:face,size:size,spacing:spacing,indent:indent,
                               justified:justified,tracking:tracking,medium:medium,red:red,paper:paper)
            if let p = part.attribute(.paragraphStyle,at:0,effectiveRange:nil) as? NSParagraphStyle, let style = p.mutableCopy() as? NSMutableParagraphStyle {
                let pad = CGFloat(margin-14)
                style.firstLineHeadIndent += pad
                style.headIndent = pad
                style.tailIndent = -pad
                style.paragraphSpacing = size * (gap == 0 ? 0.35 : gap == 2 ? 1 : 0.65)
                part.addAttribute(.paragraphStyle,value:style,range:NSRange(location:0,length:part.length))
            }
            sample.append(part)
        }
        label.attributedText = sample
    }
}

struct Selectable: UIViewRepresentable {
    @AppStorage("justified") private var justified = true
    @AppStorage("tracking") private var tracking = 1
    @AppStorage("mediumText") private var medium = false
    @AppStorage("redTitles") private var red = true
    @AppStorage("paper") private var paper = 4
    let block: Paragraph
    let entry: Entry
    let number: Int
    let marks: [Mark]
    let face: String
    let size: CGFloat
    let spacing: CGFloat
    let hit: String
    let activeRange:NSRange?
    let speaking:NSRange?
    let focus:UUID?
    let inset:CGFloat
    let indent: Bool
    let tap: () -> Void
    let listen: () -> Void
    let edit: (Mark) -> Void
    let save: (Mark) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.delegate = context.coordinator
        let tap = UITapGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.onTap))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        view.linkTextAttributes = [:]
        return view
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        if context.coordinator.measuredWidth == width, let measured = context.coordinator.measuredSize { return measured }
        let fit=uiView.sizeThatFits(CGSize(width:width,height:.greatestFiniteMagnitude))
        context.coordinator.measuredWidth=width; context.coordinator.measuredSize=fit
        return fit
    }
    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        let key = RenderKey(text:block.text, alignment:String(describing:block.alignment), flags:[block.heading,block.caption,block.credit,block.secondary,indent,justified,medium,red], prefix:block.prefixLength, face:face, size:size, spacing:spacing, tracking:tracking, paper:paper, marks:marks.map { MarkKey(id:$0.id,quote:$0.quote,offset:$0.offset,color:$0.color,unlined:$0.unlined) }, query:hit, active:activeRange, speaking:speaking, dark:view.traitCollection.userInterfaceStyle == .dark)
        if key != context.coordinator.renderKey && (view.selectedRange.length == 0 || context.coordinator.renderKey == nil) {
        context.coordinator.renderKey=key
        context.coordinator.measuredSize=nil
        let plain = block.text.replacingOccurrences(of:"**",with:"")
        let content = typeset(plain, block:block, face:face, size:size, spacing:spacing, indent:indent,
                              justified:justified, tracking:tracking, medium:medium, red:red, paper:paper)
        for range in TextMap.hits(plain,hit) {
            content.addAttribute(.backgroundColor,value:UIColor.systemYellow.withAlphaComponent(0.28),range:range)
        }
        for mark in marks {
            guard let range = block.visibleRange(mark,in:plain) else { continue }
            let index = Ink.colors.indices.contains(mark.color) ? mark.color : 0
            let color = UIColor(Ink.colors[index])
            let link = URL(string:"zhigeng-note://mark/" + mark.id.uuidString)!
            if mark.unlined == true {
                content.addAttributes([.underlineStyle:NSUnderlineStyle.single.union(.patternDot).rawValue,
                                       .underlineColor:Palette.detail(paper),.link:link],range:range)
            } else {
                content.addAttributes([.backgroundColor:color.withAlphaComponent(0.28),.link:link],range:range)
            }
        }
        for range in [speaking,activeRange].compactMap({ $0 }) where NSMaxRange(range) <= content.length {
            content.addAttribute(.backgroundColor,value:range == activeRange ? UIColor.systemOrange.withAlphaComponent(0.55) : UIColor.systemRed.withAlphaComponent(0.13),range:range)
        }
        if !view.attributedText.isEqual(to:content) { view.attributedText = content }
        }
        if let focus, context.coordinator.lastFocus != focus {
            context.coordinator.lastFocus = focus
            DispatchQueue.main.async { [weak view] in
                guard let view,view.window != nil else { return }
                var ancestor = view.superview
                while let node = ancestor,!(node is UIScrollView) { ancestor = node.superview }
                guard let scroll = ancestor as? UIScrollView else { return }
                var y:CGFloat
                if let range = activeRange ?? speaking,range.location < view.textStorage.length,
                   let point = view.position(from:view.beginningOfDocument,offset:range.location) {
                    let center = view.convert(view.caretRect(for:point),to:scroll).midY
                    if activeRange == nil && abs(center-scroll.bounds.midY) < scroll.bounds.height*0.32 { return }
                    y = center-scroll.bounds.height*0.46
                } else if inset > 0 {
                    y = view.convert(view.bounds,to:scroll).minY + min(inset,max(0,view.bounds.height-24)) - scroll.adjustedContentInset.top
                } else { return }
                let limit = scroll.contentSize.height-scroll.bounds.height+scroll.adjustedContentInset.bottom
                scroll.setContentOffset(CGPoint(x:scroll.contentOffset.x,y:max(-scroll.adjustedContentInset.top,min(limit,y))),animated:false)
            }
        }
    }
    struct MarkKey: Equatable { let id:UUID; let quote:String; let offset:Int; let color:Int; let unlined:Bool? }
    struct RenderKey: Equatable {
        let text:String; let alignment:String; let flags:[Bool]; let prefix:Int
        let face:String; let size:CGFloat; let spacing:CGFloat; let tracking:Int; let paper:Int
        let marks:[MarkKey]; let query:String; let active:NSRange?; let speaking:NSRange?; let dark:Bool
    }
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var renderKey:RenderKey?
        var measuredWidth:CGFloat=0
        var measuredSize:CGSize?

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = gestureRecognizer.view as? UITextView, view.selectedRange.length == 0 else { return false }
            guard let range = view.characterRange(at:touch.location(in:view)) else { return true }
            let index = view.offset(from:view.beginningOfDocument,to:range.start)
            guard index >= 0 && index < view.attributedText.length else { return true }
            return view.attributedText.attribute(.link,at:index,effectiveRange:nil) == nil
        }
        @objc func onTap() { parent.tap() }
        var lastFocus:UUID?
        var parent: Selectable
        init(_ parent: Selectable) { self.parent = parent }
        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard range.length > 0,range.location >= 0,NSMaxRange(range) <= textView.textStorage.length else { return nil }
            let text = textView.text as NSString
            let quote = text.substring(with:range)
            let value = parent
            let draft = Mark(entry:value.entry,paragraph:value.number,offset:range.location + value.block.prefixLength,quote:quote)
            let existing = value.marks.first { mark in
                guard let old = value.block.visibleRange(mark,in:text as String) else { return false }
                return NSIntersectionRange(old,range).length > 0
            }
            var actions = suggestedActions
            actions.insert(UIAction(title:"朗读",image:UIImage(systemName:"speaker.wave.2")) { [weak textView] _ in
                textView?.selectedRange = NSRange(location:0,length:0)
                value.listen()
            },at:0)
            if let existing {
                actions.insert(UIAction(title:"编辑笔记") { [weak textView] _ in textView?.selectedRange=NSRange(location:0,length:0); value.edit(existing) },at:0)
            } else {
                actions.insert(UIAction(title:"想法") { [weak textView] _ in
                    textView?.selectedRange=NSRange(location:0,length:0)
                    var thought = draft; thought.unlined = true; value.edit(thought)
                },at:0)
                let colors = Ink.names.indices.map { index in
                    UIAction(title:Ink.names[index],image:UIImage(systemName:"circle.fill")?.withTintColor(UIColor(Ink.colors[index]),renderingMode:.alwaysOriginal)) { [weak textView] _ in
                        textView?.selectedRange = NSRange(location:0,length:0)
                        var mark = draft
                        mark.color = index; mark.unlined = false; UserDefaults.standard.set(index,forKey:"lastHighlightColor")
                        value.save(mark)
                    }
                }
                actions.insert(UIMenu(title:"颜色",image:UIImage(systemName:"paintpalette"),children:colors),at:min(2,actions.count))
                actions.insert(UIAction(title:"划线",image:UIImage(systemName:"highlighter")) { [weak textView] _ in
                    textView?.selectedRange = NSRange(location:0,length:0)
                    var mark=draft
                    mark.color=UserDefaults.standard.integer(forKey:"lastHighlightColor")
                    if !Ink.colors.indices.contains(mark.color) { mark.color=0 }
                    mark.unlined=false
                    value.save(mark)
                },at:0)
            }
            return UIMenu(children:actions)
        }
        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem,
                      defaultAction: UIAction) -> UIAction? {
            guard case .link(let url) = textItem.content, url.scheme == "zhigeng-note",
                  let mark = parent.marks.first(where: { $0.id.uuidString == url.lastPathComponent }) else { return nil }
            return UIAction(title: "编辑笔记") { [weak self] _ in self?.parent.edit(mark) }
        }
    }
}
