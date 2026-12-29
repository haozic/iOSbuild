import Foundation

// The publisher's issue-directory date, never guessed from article dates.
struct PublicationDates: Codable {
    static let path = "data/reader/sources-v2.json"
    struct Source: Codable {
        let id: String
        let kind: String
        let issueDates: [String: String]?
    }
    let schema: Int
    let version: String?
    let sources: [Source]

    static func label(_ value: String, issueYear: Int) -> String? {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard value.count == 10, parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1900...2200).contains(y), (1...12).contains(m), (1...31).contains(d) else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(from: DateComponents(year: y, month: m, day: d)),
              calendar.component(.year, from:date) == y,
              calendar.component(.month, from:date) == m,
              calendar.component(.day, from:date) == d else { return nil }
        return (y == issueYear ? "" : "\(y)年") + "\(m)月\(d)日发布"
    }

    func label(source: Publication, year: Int, number: Int) -> String? {
        guard schema == 2, source != .studytimes,
              let item = sources.first(where: { $0.id == source.id && $0.kind == "magazine" }),
              let date = item.issueDates?["\(year)-\(number)"] else { return nil }
        return Self.label(date, issueYear: year)
    }
}
