import Foundation
import XCTest
@testable import PrismCore

final class DiscoveryRemovalTests: XCTestCase {
    private let fm = FileManager.default

    func testDiscoverySkipsPackageContentsAndDeduplicatesSymlinks() throws {
        try fixtureDirectory { root in
            let primary = try makeApp("Editor", id: "test.editor", in: root)
            _ = try makeApp("Editor Copy", id: "test.editor", in: root)
            _ = try makeApp("Nested", id: "test.nested", in: primary.appendingPathComponent("Contents"))
            _ = try makeApp("Helper", id: "test.helper", in: root, background: true)
            try fm.createSymbolicLink(at: root.appendingPathComponent("Alias.app"), withDestinationURL: primary)
            let absent = root.appendingPathComponent("Missing")
            let result = ApplicationDiscovery.scan(roots: [root.path, absent.path])
            XCTAssertEqual(result.apps.count, 2)
            XCTAssertEqual(Set(result.apps.map(\.bundleID)), ["test.editor"])
            XCTAssertEqual(Set(result.apps.map(\.id)).count, 2)
            XCTAssertEqual(result.unavailable, [absent.path])
        }
    }

    func testSizeAndEligibilityRejectProtectedMissingAndPermissionDeniedApps() throws {
        try fixtureDirectory { root in
            let fixture = try makeApp("Fixture", id: "test.fixture", in: root)
            let app = try XCTUnwrap(ApplicationDiscovery.scan(roots: [root.path]).apps.first)
            XCTAssertGreaterThan(try XCTUnwrap(AppRemoval.size(app)), 0)
            XCTAssertNil(AppRemoval.eligibility(app, ownPath: "/not-self", roots: [root.path]))
            XCTAssertEqual(AppRemoval.eligibility(app, ownPath: fixture.path, roots: [root.path]), .protected)
            XCTAssertEqual(AppRemoval.eligibility(app, ownPath: "/not-self", roots: [root.path],
                                                  fileManager: DeniedRemovalFileManager()), .permission)
            try fm.removeItem(at: fixture)
            XCTAssertNil(AppRemoval.size(app))
            XCTAssertEqual(AppRemoval.eligibility(app, ownPath: "/not-self", roots: [root.path]), .missing)
            let system = InstalledApp(name: "System", path: "/System/Applications/System.app", bundleID: nil,
                                      version: nil, added: nil, modified: nil)
            XCTAssertEqual(AppRemoval.eligibility(system, ownPath: "/not-self", roots: ["/System/Applications"]), .protected)
        }
    }

    func testConfirmedRemovalMovesOnlyTheSelectedBundle() throws {
        try fixtureDirectory { root in
            let chosen = try makeApp("Chosen", id: "test.chosen", in: root)
            let other = try makeApp("Other", id: "test.other", in: root)
            let app = try XCTUnwrap(ApplicationDiscovery.scan(roots: [root.path]).apps.first { $0.path == chosen.path })
            let simulatedTrash = root.appendingPathComponent("FixtureTrash", isDirectory: true)
            try fm.createDirectory(at: simulatedTrash, withIntermediateDirectories: false)
            let backend = FixtureTrashFileManager(destination: simulatedTrash)
            try AppRemoval.trash(app, ownPath: "/not-self", roots: [root.path], fileManager: backend)
            XCTAssertFalse(fm.fileExists(atPath: chosen.path))
            XCTAssertTrue(fm.fileExists(atPath: other.path))
            XCTAssertTrue(fm.fileExists(atPath: simulatedTrash.appendingPathComponent(chosen.lastPathComponent).path))
            XCTAssertThrowsError(try AppRemoval.trash(app, ownPath: "/not-self", roots: [root.path], fileManager: backend)) {
                XCTAssertEqual($0 as? RemovalProblem, .missing)
            }
        }
    }

    func testConfigurationFileWritesAndRestores() throws {
        try fixtureDirectory { root in
            let file = StateFile(url: root.appendingPathComponent("config/launcher.json"))
            var state = LauncherState()
            state.preferences.browsing = .scroll
            state.preferences.showLabels = false
            try file.write(state)
            XCTAssertEqual(try file.read(), state)
        }
    }

    private func fixtureDirectory(_ action: (URL) throws -> Void) throws {
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try action(root)
    }

    private func makeApp(_ name: String, id: String, in root: URL, background: Bool = false) throws -> URL {
        let url = root.appendingPathComponent(name + ".app", isDirectory: true)
        let contents = url.appendingPathComponent("Contents")
        let executables = contents.appendingPathComponent("MacOS")
        try fm.createDirectory(at: executables, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": id, "CFBundleName": name, "CFBundlePackageType": "APPL",
            "CFBundleExecutable": "Fixture", "CFBundleShortVersionString": "1.0", "LSBackgroundOnly": background
        ]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        let executable = executables.appendingPathComponent("Fixture")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: executable)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return url
    }
}

private final class DeniedRemovalFileManager: FileManager, @unchecked Sendable {
    override func isDeletableFile(atPath path: String) -> Bool { false }
}

private final class FixtureTrashFileManager: FileManager, @unchecked Sendable {
    private let destination: URL

    init(destination: URL) {
        self.destination = destination
        super.init()
    }

    override func trashItem(at url: URL, resultingItemURL: AutoreleasingUnsafeMutablePointer<NSURL?>?) throws {
        let location = destination.appendingPathComponent(url.lastPathComponent)
        try moveItem(at: url, to: location)
        resultingItemURL?.pointee = location as NSURL
    }
}
