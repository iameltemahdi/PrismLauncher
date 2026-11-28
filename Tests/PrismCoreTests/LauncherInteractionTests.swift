import XCTest
@testable import PrismCore

final class LauncherInteractionTests: XCTestCase {
    func testRangeSelectionShrinksWithoutLosingManualChoices() {
        let slots: [Slot] = [.app("a"), .folder(UUID()), .app("b"), .empty(UUID()), .app("c"), .app("d"), .app("e")]
        var selection = AppSelection()
        selection.toggle("a")
        selection.toggle("c")
        selection.extend(to: "e", in: slots)
        XCTAssertEqual(selection.ids, ["a", "c", "d", "e"])
        selection.extend(to: "d", in: slots)
        XCTAssertEqual(selection.ids, ["a", "c", "d"])
        selection.toggle("c")
        XCTAssertEqual(selection.ids, ["a", "d"])
        selection.clear()
        XCTAssertTrue(selection.ids.isEmpty)
    }

    func testSelectAllOnlySelectsApplicationsAndKeyboardRangeCanStartAtFocus() {
        let slots: [Slot] = [.app("a"), .folder(UUID()), .app("b"), .empty(UUID()), .app("c")]
        var selection = AppSelection()
        selection.extend(to: "c", in: slots, startingAt: "b")
        XCTAssertEqual(selection.ids, ["b", "c"])
        selection.selectAll(in: slots)
        XCTAssertEqual(selection.ids, ["a", "b", "c"])
    }

    func testSearchIndexRanksExactAndPrefixMatchesAndKeepsHiddenAppsOutOfGrid() {
        let apps = [
            app("Notes Plus"), app("Notes"), app("Éditeur", id: "vendor.notes.edit"),
            app("Hidden Notes"), app("Archive")
        ]
        var details = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, AppDetails($0)) })
        details[apps[3].id]?.hidden = true
        details[apps[4].id]?.nameOverride = "Notes Reading"
        let index = LauncherSearch(apps: apps, details: details)

        XCTAssertEqual(index.matches(" notes ").map(\.name), ["Notes", "Notes Plus", "Archive", "Éditeur"])
        XCTAssertEqual(index.matches("vend edit").map(\.name), ["Éditeur"])
        XCTAssertEqual(index.matches("editeur"), [apps[2]])
        XCTAssertEqual(index.matches("hidden"), [])
        XCTAssertEqual(index.matches("hidden", includeHidden: true), [apps[3]])
        XCTAssertEqual(index.matches(""), [apps[0], apps[1], apps[2], apps[4]])
    }

    private func app(_ name: String, id: String? = nil) -> InstalledApp {
        InstalledApp(name: name, path: "/Applications/\(name).app", bundleID: id,
                     version: nil, added: nil, modified: nil)
    }
}
