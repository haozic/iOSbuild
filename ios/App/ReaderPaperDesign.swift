import Foundation

// IDs 0–4 were saved by earlier versions. Never renumber these values.
struct ReaderPaperDesign: Equatable {
    let id:Int
    let name:String
    let base:Int
    let ink:Int
    let detail:Int
    let accent:Int
    let dark:Bool
    let texture:Bool

    static let presets:[Self] = [
        Self(id:0,name:"纯白",base:0xffffff,ink:0x2b2726,detail:0x66605e,accent:0xa83232,dark:false,texture:false),
        Self(id:1,name:"米黄",base:0xf3ebd8,ink:0x393329,detail:0x665d4b,accent:0xa83232,dark:false,texture:false),
        Self(id:2,name:"青绿",base:0xe4ede3,ink:0x28372d,detail:0x536559,accent:0xa83232,dark:false,texture:false),
        Self(id:3,name:"新闻纸",base:0xe1e0dc,ink:0x272726,detail:0x5b5b58,accent:0xa83232,dark:false,texture:true),
        Self(id:4,name:"纸白",base:0xf5f1e8,ink:0x2b2b28,detail:0x5c5d59,accent:0xa83232,dark:false,texture:false),
        Self(id:5,name:"夜间",base:0x18191b,ink:0xc6c2ba,detail:0xa6a5a5,accent:0xe3a19a,dark:true,texture:false),
        Self(id:6,name:"靛蓝纸",base:0x293753,ink:0xf3eddc,detail:0xc7cedd,accent:0xf0b9a9,dark:true,texture:true)
    ]
    static let visible = [0,4,2,3,6,5]
    static func paper(_ id:Int) -> Self { presets.first { $0.id == id } ?? presets[4] }
    // Indigo and explicit night are reader-only papers; system dark overrides the other papers.
    static func active(_ id:Int, systemDark:Bool) -> Self {
        if id == 6 || id == 5 { return paper(id) }
        return systemDark ? paper(5) : paper(id)
    }
    static func textSize(base:Double, scale:Double, followsSystem:Bool) -> Double {
        min(30,max(15,base)) * (followsSystem ? min(2.2,max(0.8,scale)) : 1)
    }
}
