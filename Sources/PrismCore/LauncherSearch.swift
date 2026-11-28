import Foundation

struct LauncherSearch {
    private struct Entry {
        let app: InstalledApp
        let displayName: String
        let label: String
        let original: String
        let identifier: String
        let hidden: Bool
    }

    private let entries: [Entry]
    private let discovered: [InstalledApp]
    private let visible: [InstalledApp]

    init(apps: [InstalledApp], details: [String: AppDetails]) {
        discovered = apps
        let records = apps.map { app in
            let customization = details[app.id]
            let displayName = customization?.nameOverride ?? app.name
            return Entry(app: app, displayName: displayName, label: SearchIndex.key(displayName),
                         original: SearchIndex.key(app.name), identifier: SearchIndex.key(app.bundleID ?? ""),
                         hidden: customization?.hidden == true)
        }
        visible = records.filter { !$0.hidden }.map(\.app)
        entries = records.sorted {
            let order = $0.displayName.localizedStandardCompare($1.displayName)
            return order == .orderedSame ? $0.app.path < $1.app.path : order == .orderedAscending
        }
    }

    func matches(_ query: String, includeHidden: Bool = false) -> [InstalledApp] {
        let tokens = SearchIndex.tokens(in: query)
        guard !tokens.isEmpty else { return includeHidden ? discovered : visible }
        let phrase = tokens.joined(separator: " ")
        var exact = [InstalledApp]()
        var prefix = [InstalledApp]()
        var partial = [InstalledApp]()

        for record in entries where includeHidden || !record.hidden {
            if record.label == phrase || record.original == phrase {
                exact.append(record.app)
            } else if record.label.hasPrefix(phrase) || record.original.hasPrefix(phrase) {
                prefix.append(record.app)
            } else if tokens.allSatisfy({
                record.label.contains($0) || record.original.contains($0) || record.identifier.contains($0)
            }) {
                partial.append(record.app)
            }
        }
        return exact + prefix + partial
    }
}
