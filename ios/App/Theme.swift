import SwiftUI

enum Palette {
    static func rgb(_ hex: Int) -> UIColor {
        UIColor(red: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    static func pair(_ day: Int, _ night: Int) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? rgb(night) : rgb(day) }
    }
    static let text = pair(0x252527, 0xc6c6c8)
    static let detail = pair(0x66666c, 0xa1a1a7)
    static func ink(_ id:Int) -> UIColor {
        UIColor { traits in rgb(ReaderPaperDesign.active(id,systemDark:traits.userInterfaceStyle == .dark).ink) }
    }
    static func detail(_ id:Int) -> UIColor {
        UIColor { traits in rgb(ReaderPaperDesign.active(id,systemDark:traits.userInterfaceStyle == .dark).detail) }
    }
    static func heading(_ id:Int) -> UIColor {
        UIColor { traits in rgb(ReaderPaperDesign.active(id,systemDark:traits.userInterfaceStyle == .dark).accent) }
    }
    static let heading = pair(0xa83232, 0xdc8585)
}

extension Color {
    static let readerAccent = Color(uiColor: Palette.pair(0xa64039, 0xe9a199))
    static let selectedInk = Color(uiColor: Palette.pair(0xa64039, 0xefafa5))
    static let selectionFill = Color(uiColor: Palette.pair(0xf3e6e3, 0x4b3b42))
    static let pageBase = Color(uiColor: Palette.pair(0xf5f5f3, 0x161618))
    static let pageText = Color(uiColor: Palette.text)
    static let detailText = Color(uiColor: Palette.detail)
    static let nightPaper = Color(uiColor: Palette.rgb(0x191a1d))
    // Preserve persisted paper IDs from 1.x.
    static let papers = ReaderPaperDesign.presets.map { Color(uiColor:Palette.rgb($0.base)) }
    static func paper(_ id:Int, _ scheme:ColorScheme) -> Color {
        Color(uiColor:Palette.rgb(ReaderPaperDesign.active(id,systemDark:scheme == .dark).base))
    }
    static func readingInk(_ id:Int,_ scheme:ColorScheme) -> Color {
        Color(uiColor:Palette.rgb(ReaderPaperDesign.active(id,systemDark:scheme == .dark).ink))
    }
    static func readingDetail(_ id:Int,_ scheme:ColorScheme) -> Color {
        Color(uiColor:Palette.rgb(ReaderPaperDesign.active(id,systemDark:scheme == .dark).detail))
    }
    static func readingAccent(_ id:Int,_ scheme:ColorScheme) -> Color {
        Color(uiColor:Palette.rgb(ReaderPaperDesign.active(id,systemDark:scheme == .dark).accent))
    }
}

struct ReaderPaperSurface: View {
    let paper:Int
    let scheme:ColorScheme
    var body:some View {
        let design = ReaderPaperDesign.active(paper,systemDark:scheme == .dark)
        ZStack {
            Color(uiColor:Palette.rgb(design.base))
            if design.texture {
                Image("ReaderPaperGrain").resizable(resizingMode:.tile)
                    .blendMode(.softLight).opacity(design.dark ? 0.34:0.22)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ReadingRing: View {
    let percent: Int
    var body: some View {
        ZStack {
            Circle().stroke(.secondary.opacity(0.15),lineWidth:2)
            Circle().trim(from:0,to:CGFloat(percent)/100).stroke(Color.readerAccent,style:StrokeStyle(lineWidth:2,lineCap:.round))
                .rotationEffect(.degrees(-90))
            Text("\(percent)%").font(.system(size:11,weight:.medium)).monospacedDigit().foregroundStyle(Color.detailText)
        }.frame(width:42,height:42).accessibilityLabel("已读 \(percent)%")
    }
}

extension View {
    @ViewBuilder func floatingSurface<S: Shape>(_ shape:S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in:shape)
        } else {
            self.background(.regularMaterial,in:shape).overlay { shape.stroke(.primary.opacity(0.07)) }
        }
    }
}
