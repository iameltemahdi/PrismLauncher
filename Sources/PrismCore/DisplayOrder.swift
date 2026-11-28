import Foundation

extension Organization {
    func displayName(of app: InstalledApp) -> String { apps[app.id]?.nameOverride ?? app.name }

    func displayOrder(installed: [String: InstalledApp], preferences: Preferences) -> [Slot] {
        let visible = visibleOrder(installed: installed)
        guard preferences.sort != .custom else { return visible }
        let foldersByID = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) })
        let entries = visible.compactMap { slot -> (Slot, String, Date?)? in
            switch slot {
            case .app(let id):
                guard let app = installed[id] else { return nil }
                let date = preferences.sort == .added ? app.added ?? apps[id]?.firstSeen : apps[id]?.lastOpened
                return (slot, displayName(of: app), date)
            case .folder(let id):
                guard let folder = foldersByID[id] else { return nil }
                return (slot, folder.name, nil)
            case .empty: return nil
            }
        }
        return entries.enumerated().sorted {
            let lhs = $0.element
            let rhs = $1.element
            if preferences.sort != .name, lhs.2 != rhs.2 {
                guard let left = lhs.2 else { return false }
                guard let right = rhs.2 else { return true }
                return preferences.ascending ? left < right : left > right
            }
            let order = lhs.1.localizedStandardCompare(rhs.1)
            if order == .orderedSame { return $0.offset < $1.offset }
            return preferences.ascending ? order == .orderedAscending : order == .orderedDescending
        }.map { $0.element.0 }
    }
}
