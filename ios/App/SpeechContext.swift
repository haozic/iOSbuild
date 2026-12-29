import Foundation

struct SpeechContextLine:Identifiable {
    let paragraph:Int
    let offset:Int
    let text:String
    let active:Bool
    var id:String { "\(paragraph)-\(offset)" }
}
enum SpeechContext {
    static func lines(title:String,blocks:[Paragraph],paragraph:Int,sentence:NSRange,neighbors:Int = 2) -> [SpeechContextLine] {
        guard paragraph >= -1, paragraph < blocks.count else { return [] }
        func row(_ index:Int) -> [SpeechContextLine] {
            let string:String
            if index == -1 { string = title }
            else {
                let block = blocks[index]
                if block.image != nil { return [] }
                string = block.text.replacingOccurrences(of:"**",with:"")
                if string == title+"※" { return [] }
            }
            let ns = string as NSString
            let ranges = TextMap.sentences(string)
            let target = ranges.first(where:{ NSLocationInRange(sentence.location,$0) }) ?? ranges.first
            return ranges.filter { NSMaxRange($0) <= ns.length && $0.length > 0 }.map {
                SpeechContextLine(paragraph:index,offset:$0.location,text:ns.substring(with:$0),active:index == paragraph && $0 == target)
            }
        }
        let current = row(paragraph)
        guard let active = current.firstIndex(where:\.active) else { return [] }
        var left = Array(current.prefix(active).suffix(neighbors)), right = Array(current.dropFirst(active+1).prefix(neighbors))
        var before = paragraph-1, after = paragraph+1
        while left.count < neighbors && before >= -1 {
            left = Array((row(before)+left).suffix(neighbors)); before -= 1
        }
        while right.count < neighbors && after < blocks.count {
            right = Array((right+row(after)).prefix(neighbors)); after += 1
        }
        return left + [current[active]] + right
    }
}
