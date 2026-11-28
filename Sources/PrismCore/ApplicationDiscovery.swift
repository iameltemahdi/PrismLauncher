import Foundation

struct DiscoveryResult: Sendable {
    var apps: [InstalledApp] = []
    var unavailable: [String] = []
}

enum ApplicationDiscovery {
    static var defaults: [String] {
        ["/Applications", FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications").path, "/System/Applications"]
    }

    static func scan(roots: [String], excluding exclude: String? = nil) -> DiscoveryResult {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .addedToDirectoryDateKey,
            .creationDateKey, .contentModificationDateKey
        ]
        var result = DiscoveryResult()
        var visited = Set<String>()
        var appsByPath = [String: InstalledApp]()
        let exclude = exclude.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }

        for path in roots {
            let root = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
            var pending = [(root, 0)]
            while let (directory, depth) = pending.popLast() {
                guard visited.count < 2_500, visited.insert(directory.path).inserted else { continue }
                let children: [URL]
                do {
                    children = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys),
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants])
                } catch {
                    if depth == 0, !defaults.contains(path) || fm.fileExists(atPath: path) {
                        result.unavailable.append(path)
                    }
                    continue
                }
                for child in children {
                    let values = try? child.resourceValues(forKeys: keys)
                    if child.pathExtension.lowercased() == "app" {
                        let url = child.resolvingSymlinksInPath().standardizedFileURL
                        guard url.path != exclude, appsByPath[url.path] == nil,
                              let bundle = Bundle(url: url),
                              let info = bundle.infoDictionary,
                              info["CFBundlePackageType"] as? String == "APPL",
                              info["LSBackgroundOnly"] as? Bool != true,
                              let executable = bundle.executableURL,
                              fm.isExecutableFile(atPath: executable.path) else { continue }
                        let name = localizedName(bundle)
                            ?? fm.displayName(atPath: child.path).removingAppExtension
                        let actual = try? url.resourceValues(forKeys: keys)
                        appsByPath[url.path] = InstalledApp(
                            name: name, path: url.path, bundleID: bundle.bundleIdentifier,
                            version: info["CFBundleShortVersionString"] as? String
                                ?? info["CFBundleVersion"] as? String,
                            added: actual?.addedToDirectoryDate ?? actual?.creationDate,
                            modified: actual?.contentModificationDate
                        )
                    } else if depth < 3, values?.isDirectory == true, values?.isPackage != true,
                              values?.isSymbolicLink != true, child.pathExtension.isEmpty {
                        pending.append((child, depth + 1))
                    }
                }
            }
        }

        result.apps = appsByPath.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.path < $1.path : order == .orderedAscending
        }
        return result
    }

    private static func localizedName(_ bundle: Bundle) -> String? {
        let keys = ["CFBundleDisplayName", "CFBundleName"]
        for info in [bundle.localizedInfoDictionary, bundle.infoDictionary] {
            for key in keys {
                if let name = info?[key] as? String, !name.isEmpty { return name }
            }
        }
        return nil
    }
}

private extension String {
    var removingAppExtension: String {
        lowercased().hasSuffix(".app") ? String(dropLast(4)) : self
    }
}
