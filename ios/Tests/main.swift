import Foundation

let starter = URL(fileURLWithPath:"ios/build/Starter",isDirectory:true)
let manifest = try Data(contentsOf:starter.appendingPathComponent("sources-v2.json"))
try verifyManagedSources(manifest)
let cache = try JSONDecoder().decode(ReaderIndex.self,from:Data(contentsOf:starter.appendingPathComponent("cache.json")))
precondition(cache.valid)
for source in Publication.builtIns {
    let catalog = try JSONDecoder().decode([Issue].self,from:Data(contentsOf:starter.appendingPathComponent(source.id+".json")))
    precondition(!catalog.isEmpty && catalog.allSatisfy { $0.source == source })
    precondition(catalog.first!.year > 1900)
    print("Starter catalog validated:",source.id,catalog.count)
}
try verifyReaderExperience()
try verifyNavigationHistory()
try verifyNewIssueReminderPolicy()
try testArticleExports(URL(fileURLWithPath:"ios/build/export-smoke",isDirectory:true))
print("All standalone iOS regression tests passed")
