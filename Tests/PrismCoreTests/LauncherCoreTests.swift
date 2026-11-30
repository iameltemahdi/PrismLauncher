import Foundation
import XCTest
@testable import PrismCore

final class LauncherCoreTests: XCTestCase {
    private func app(_ name: String, bundle: String? = nil, path: String? = nil, added: Date? = nil) -> InstalledApp {
        InstalledApp(name: name, path: path ?? "/test-apps/\(name).app", bundleID: bundle,
                     version: "1.2", added: added, modified: nil)
    }

    func testDefaultAndWidePagination() {
        var settings = Preferences()
        let standard = GridGeometry(width: 1_500, height: 700, preferences: settings)
        XCTAssertEqual(standard.capacity, 35)
        XCTAssertEqual(standard.pageCount(for: 76), 3)
        XCTAssertEqual(standard.range(of: 1, count: 76), 35..<70)
        settings.columns = 9
        let wide = GridGeometry(width: 1_500, height: 700, preferences: settings)
        XCTAssertEqual(wide.capacity, 45)
        XCTAssertEqual(wide.range(of: 3, count: 76), 45..<76)
        XCTAssertEqual(wide.range(of: 1, count: 0), 0..<0)
    }

    func testSettingsBoundsAndSmallDisplay() {
        var settings = Preferences()
        settings.columns = 500
        settings.rows = -1
        settings.glass = -0.4
        settings.validate()
        XCTAssertEqual(settings.columns, 12)
        XCTAssertEqual(settings.rows, 2)
        XCTAssertEqual(settings.glass, 0)
        let small = GridGeometry(width: 260, height: 112, preferences: settings)
        XCTAssertEqual(small.columns, 4)
        XCTAssertEqual(small.rows, 1)
    }

    func testSearchMatchesAliasesOriginalNamesAndIdentifiers() {
        let label = SearchIndex.key("Éditeur Vidéo")
        let name = SearchIndex.key("Vidéothèque")
        let identifier = SearchIndex.key("com.acme.VIDEO")
        let score: (String) -> Int? = { query in
            SearchIndex.score(SearchIndex.tokens(in: query), label: label, original: name, identifier: identifier)
        }
        XCTAssertEqual(score(" éditeur VIDÉO "), 0)
        XCTAssertEqual(score("videotheque"), 0)
        XCTAssertEqual(score("éditeur"), 1)
        XCTAssertEqual(score("com.acme video"), 2)
        XCTAssertNil(score("éditeur audio"))
        XCTAssertEqual(SearchIndex.tokens(in: "\n  \t"), [])
    }

    func testDragFromSortedGridKeepsDisplayedOrderAndHiddenEntries() throws {
        let first = app("Zebra")
        let hidden = app("Hidden")
        let target = app("Alpha")
        let member = app("Member")
        let installed = Dictionary(uniqueKeysWithValues: [first, hidden, target, member].map { ($0.id, $0) })
        var state = LauncherState()
        state.organization.reconcile([first, hidden, target, member])
        state.organization.hide([hidden.id], true)
        state.organization.order.insert(.empty(UUID()), at: 1)
        let existing = try XCTUnwrap(state.organization.createFolder(name: "Tools", members: [member.id]))
        state.preferences.sort = .name
        let displayed = state.organization.displayOrder(installed: installed, preferences: state.preferences)
        state.organization.adoptDisplayedOrder(displayed)
        state.preferences.sort = .custom
        XCTAssertEqual(state.organization.visibleOrder(installed: installed), displayed)

        let group = try XCTUnwrap(state.organization.createFolder(name: "New Folder", members: [target.id, first.id],
                                                                  at: .app(target.id)))
        let reopened = try StateFile.decode(StateFile.encode(state))
        XCTAssertEqual(reopened.organization.folder(containing: first.id)?.id, group)
        XCTAssertEqual(reopened.organization.folder(containing: member.id)?.id, existing)
        XCTAssertTrue(reopened.organization.order.contains(.app(hidden.id)))
        XCTAssertEqual(reopened.organization.visibleOrder(installed: installed), [.folder(group), .folder(existing)])
    }

    func testReplacementIconChoicesKeepTheirSavedIdentifiers() throws {
        let selections: [(String, IconStyle)] = [("prism", .prism), ("cobalt", .searchGrid),
                                                 ("spectrum", .colorGrid), ("rocket", .classicRocket)]
        for (saved, style) in selections {
            let input = Data("{\"iconStyle\":\"\(saved)\"}".utf8)
            let prefs = try JSONDecoder().decode(Preferences.self, from: input)
            XCTAssertEqual(prefs.iconStyle, style)
            XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs)).iconStyle, style)
        }
    }

    func testCustomOrderSurvivesDerivedSortAndBrowsingChange() {
        let apps = [app("Zulu"), app("Alpha"), app("Bravo")]
        let installed = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        var layout = Organization()
        layout.reconcile(apps)
        var preferences = Preferences()
        let order = layout.displayOrder(installed: installed, preferences: preferences)
        preferences.sort = .name
        XCTAssertEqual(layout.displayOrder(installed: installed, preferences: preferences),
                       [apps[1], apps[2], apps[0]].map { .app($0.id) })
        preferences.browsing = .scroll
        preferences.sort = .custom
        XCTAssertEqual(layout.displayOrder(installed: installed, preferences: preferences), order)
    }

    func testDatesLeaveUnknownDatesAfterDatedApps() {
        let apps = [app("Old", added: Date(timeIntervalSince1970: 1)), app("New", added: Date(timeIntervalSince1970: 8)), app("Other")]
        let installed = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        var layout = Organization()
        layout.reconcile(apps, now: Date(timeIntervalSince1970: 4))
        layout.apps[apps[1].id]?.lastOpened = Date(timeIntervalSince1970: 9)
        var preferences = Preferences()
        preferences.sort = .added
        XCTAssertEqual(layout.displayOrder(installed: installed, preferences: preferences),
                       [apps[0], apps[2], apps[1]].map { .app($0.id) })
        preferences.sort = .opened
        preferences.ascending = false
        XCTAssertEqual(layout.displayOrder(installed: installed, preferences: preferences).first, .app(apps[1].id))
    }

    func testMovingToPageAndCompactingKeepsCanonicalOrder() throws {
        let apps = (0..<36).map { app("App \($0)") }
        let installed = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        var layout = Organization()
        layout.reconcile(apps)
        layout.move([apps[0].id], to: 35, installed: installed)
        XCTAssertEqual(layout.visibleOrder(installed: installed)[35], .app(apps[0].id))
        layout.move([apps[1].id], to: 70, installed: installed)
        XCTAssertEqual(layout.visibleOrder(installed: installed)[70], .app(apps[1].id))
        layout.hide([apps[2].id], true)
        layout.compact()
        XCTAssertEqual(layout.visibleOrder(installed: installed).count, 35)
        XCTAssertTrue(layout.apps[apps[2].id]?.hidden == true)
        XCTAssertEqual(layout.visibleOrder(installed: installed).last, .app(apps[1].id))
    }

    func testFreshDiscoveryGroupsUtilitiesAndRespectsUngrouping() throws {
        let finder = app("Finder")
        let console = app("Console", path: "/System/Applications/Utilities/Console.app")
        let terminal = app("Terminal", path: "/System/Applications/Utilities/Terminal.app")
        let apps = [finder, console, terminal]
        var organization = Organization()

        organization.reconcile(apps, utilitiesFolderName: "Utilities")
        let folder = try XCTUnwrap(organization.folders.first)
        XCTAssertEqual(folder.name, "Utilities")
        XCTAssertEqual(folder.members, [console.id, terminal.id])
        XCTAssertEqual(organization.order, [.app(finder.id), .folder(folder.id)])

        organization.ungroup(folder.id)
        organization.reconcile(apps, utilitiesFolderName: "Utilities")
        XCTAssertTrue(organization.folders.isEmpty)
        XCTAssertEqual(organization.order, apps.map { .app($0.id) })
    }

    func testFolderReorderHideRestoreAndUngroup() throws {
        let apps = [app("Alpha"), app("Bravo"), app("Charlie"), app("Delta")]
        let installed = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        var layout = Organization()
        layout.reconcile(apps)
        let folder = try XCTUnwrap(layout.createFolder(name: " Tools ", members: [apps[1].id, apps[2].id, apps[2].id], at: .app(apps[1].id)))
        XCTAssertEqual(layout.folders[0].name, "Tools")
        XCTAssertEqual(layout.folders[0].members.count, 2)
        layout.reorderMember(apps[2].id, before: apps[1].id, in: folder, after: false)
        layout.hide([apps[1].id], true)
        XCTAssertEqual(layout.folder(containing: apps[1].id)?.id, folder)
        layout.hide([apps[1].id], false)
        layout.ungroup(folder)
        XCTAssertEqual(layout.visibleOrder(installed: installed), [apps[0], apps[2], apps[1], apps[3]].map { .app($0.id) })
        XCTAssertTrue(layout.folders.isEmpty)
    }

    func testDroppingIntoAndOutOfFolderAndReorderingFolder() throws {
        let apps = [app("Alpha"), app("Bravo"), app("Charlie")]
        let installed = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        var layout = Organization()
        layout.reconcile(apps)
        let folder = try XCTUnwrap(layout.createFolder(name: "Work", members: [apps[0].id], at: .app(apps[0].id)))
        layout.move([apps[1].id], into: folder)
        XCTAssertFalse(layout.order.contains(.app(apps[1].id)))
        layout.move([apps[1].id], to: 1, installed: installed)
        XCTAssertNil(layout.folder(containing: apps[1].id))
        layout.moveSlot(.folder(folder), to: 2, installed: installed)
        XCTAssertEqual(layout.order, [.app(apps[1].id), .app(apps[2].id), .folder(folder)])
    }

    func testMovedAppRetainsCustomizationOnlyForUnambiguousIdentity() throws {
        let original = app("Notes", bundle: "test.notes")
        let replacement = app("Notes", bundle: "test.notes", path: "/moved/Notes.app")
        var layout = Organization()
        layout.reconcile([original])
        layout.rename(original.id, to: "Writing")
        layout.hide([original.id], true)
        layout.reconcile([])
        XCTAssertEqual(layout.apps[original.id]?.nameOverride, "Writing")
        layout.reconcile([replacement])
        XCTAssertNil(layout.apps[original.id])
        XCTAssertEqual(layout.apps[replacement.id]?.nameOverride, "Writing")
        XCTAssertTrue(layout.apps[replacement.id]?.hidden == true)

        let additional = app("Notes", bundle: "test.notes", path: "/second/Notes.app")
        layout.reconcile([replacement, additional])
        XCTAssertNil(layout.apps[additional.id]?.nameOverride)
        XCTAssertNotEqual(additional.id, replacement.id)
    }

    func testConfigurationRoundTripPreservesMissingAndHiddenData() throws {
        let app = app("Notes")
        var state = LauncherState()
        state.preferences.columns = 9
        state.preferences.pinch = .globalModified
        state.preferences.hotCorner = .topRight
        state.preferences.shortcut = nil
        state.organization.reconcile([app])
        let folder = try XCTUnwrap(state.organization.createFolder(name: "Tools", members: [app.id]))
        state.organization.hide([app.id], true)
        state.organization.rename(app.id, to: "Ideas")
        let imported = try StateFile.decode(StateFile.encode(state))
        XCTAssertEqual(imported, state)
        XCTAssertEqual(imported.organization.folder(containing: app.id)?.id, folder)
    }

    func testBetaPreferencesMigrateAndPersist() throws {
        let legacy = try JSONDecoder().decode(Preferences.self, from: Data(#"{"iconSize":78,"glass":0.4}"#.utf8))
        XCTAssertEqual(legacy.iconSize, 78)
        XCTAssertEqual(legacy.glass, 0.4)
        XCTAssertEqual(legacy.animationSpeed, 1)
        XCTAssertTrue(legacy.showMenuBar)

        var customized = legacy
        customized.showMenuBar = false
        customized.backdropTone = .frost
        customized.tintIntensity = 2
        customized.animationSpeed = 0.1
        let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(customized))
        XCTAssertFalse(restored.showMenuBar)
        XCTAssertEqual(restored.backdropTone, .frost)
        XCTAssertEqual(restored.tintIntensity, 1)
        XCTAssertEqual(restored.animationSpeed, 0.6)
    }

    func testLegacyDockPreferencesDoNotDiscardFoldersOrGridSettings() throws {
        let utility = app("Terminal")
        var expected = LauncherState()
        expected.preferences.columns = 8
        expected.organization.reconcile([utility])
        _ = expected.organization.createFolder(name: "Tools", members: [utility.id])

        let encoded = try StateFile.encode(expected)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var preferences = try XCTUnwrap(json["preferences"] as? [String: Any])
        var organization = try XCTUnwrap(json["organization"] as? [String: Any])
        preferences["showPrismDock"] = true
        organization["pins"] = [utility.id]
        organization["configuredPins"] = true
        json["preferences"] = preferences
        json["organization"] = organization

        let old = try JSONSerialization.data(withJSONObject: json)
        let migrated = try StateFile.decode(old)
        XCTAssertEqual(migrated, expected)
        let saved = String(decoding: try StateFile.encode(migrated), as: UTF8.self)
        for key in ["showPrismDock", "pins", "configuredPins"] {
            XCTAssertFalse(saved.contains("\"\(key)\""))
        }
    }

    func testMigrationAndInvalidImport() throws {
        let old = Data(#"{"schemaVersion":1,"settings":{"columns":9,"rows":5,"showAtStartup":true,"showMenuBar":false,"hideDock":false}}"#.utf8)
        let migrated = try StateFile.decode(old)
        XCTAssertEqual(migrated.schemaVersion, 2)
        XCTAssertEqual(migrated.preferences.columns, 9)
        XCTAssertEqual(migrated.preferences.browsing, .paged)
        XCTAssertThrowsError(try StateFile.decode(Data("{}".utf8)))
        XCTAssertThrowsError(try StateFile.decode(Data(#"{"schemaVersion":80,"preferences":{},"organization":{}}"#.utf8)))
        XCTAssertThrowsError(try StateFile.decode(Data("corrupt".utf8)))
    }

    func testVersionAndRepositoryValidation() throws {
        XCTAssertTrue(try XCTUnwrap(ReleaseVersion("v1.2.0-rc.2")) < XCTUnwrap(ReleaseVersion("1.2.0")))
        XCTAssertTrue(try XCTUnwrap(ReleaseVersion("1.9.3")) < XCTUnwrap(ReleaseVersion("v2.0.0")))
        XCTAssertNil(ReleaseVersion(""))
        XCTAssertNil(ReleaseVersion("not-a-version"))
        XCTAssertTrue(ReleaseVersion.validRepository("someone/PrismLauncher"))
        XCTAssertFalse(ReleaseVersion.validRepository("https://example.com/repo"))
        XCTAssertFalse(ReleaseVersion.validRepository("someone/.."))
    }
}
