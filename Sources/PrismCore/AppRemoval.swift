import Foundation

enum RemovalProblem: Error, Equatable { case protected, missing, permission }

enum AppRemoval {
    static func eligibility(_ app: InstalledApp, ownPath: String, roots: [String],
                            fileManager fm: FileManager = .default) -> RemovalProblem? {
        let url = app.url
        let path = url.standardizedFileURL.path
        guard path == app.path, url.pathExtension.lowercased() == "app",
              path != ownPath, !path.hasPrefix("/System/"),
              !path.hasPrefix("/usr/"), !path.hasPrefix("/Library/Apple/"),
              !path.contains("/Contents/"), !path.contains("/.Trash/"),
              roots.contains(where: { root in
                  let allowed = URL(fileURLWithPath: root).resolvingSymlinksInPath().path
                  return allowed != "/" && path.hasPrefix(allowed + "/")
              }) else { return .protected }

        var directory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &directory), directory.boolValue else {
            return .missing
        }
        let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isApplicationKey])
        guard url.resolvingSymlinksInPath().path == path, values?.isSymbolicLink != true,
              let bundle = Bundle(url: url), bundle.infoDictionary?["CFBundlePackageType"] as? String == "APPL",
              bundle.bundleIdentifier == app.bundleID else { return .protected }
        return fm.isDeletableFile(atPath: path) ? nil : .permission
    }

    static func trash(_ app: InstalledApp, ownPath: String, roots: [String],
                      fileManager fm: FileManager = .default) throws {
        if let problem = eligibility(app, ownPath: ownPath, roots: roots, fileManager: fm) { throw problem }
        try fm.trashItem(at: app.url, resultingItemURL: nil)
    }

    static func size(_ app: InstalledApp) -> Int64? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        var failed = false
        guard FileManager.default.fileExists(atPath: app.path),
              let files = FileManager.default.enumerator(at: app.url, includingPropertiesForKeys: Array(keys),
                                                          errorHandler: { _, _ in failed = true; return false })
        else { return nil }
        var sum: Int64 = 0
        for case let url as URL in files {
            guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
            if values.isRegularFile == true, values.isSymbolicLink != true,
               let bytes = values.totalFileAllocatedSize ?? values.fileSize { sum += Int64(bytes) }
        }
        return failed ? nil : sum
    }
}
