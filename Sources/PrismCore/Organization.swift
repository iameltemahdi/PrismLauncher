import Foundation

struct Organization: Codable, Equatable, Sendable {
    var apps = [String: AppDetails]()
    var order = [Slot]()
    var folders = [AppFolder]()

    func folder(containing id: String) -> AppFolder? {
        folders.first { $0.members.contains(id) }
    }

    mutating func reconcile(_ discovered: [InstalledApp], now: Date = Date(), utilitiesFolderName: String? = nil) {
        let firstScan = apps.isEmpty && order.isEmpty && folders.isEmpty
        let liveIDs = Set(discovered.map(\.id))
        let liveByBundle = Dictionary(grouping: discovered.filter { $0.bundleID != nil }, by: \.bundleID)
        let oldByBundle = Dictionary(grouping: apps.filter { $0.value.bundleID != nil }, by: { $0.value.bundleID })

        for app in discovered where apps[app.id] == nil {
            if let bundleID = app.bundleID, liveByBundle[bundleID]?.count == 1,
               let old = oldByBundle[bundleID], old.count == 1, let entry = old.first,
               !liveIDs.contains(entry.key), !FileManager.default.fileExists(atPath: entry.value.originalPath) {
                migrate(entry.key, to: app, details: entry.value)
            } else {
                apps[app.id] = AppDetails(app, now: now)
                order.append(.app(app.id))
            }
        }
        normalize()
        if firstScan, let utilitiesFolderName {
            let utilities = discovered.filter { $0.path.hasPrefix("/System/Applications/Utilities/") }.map(\.id)
            if utilities.count > 1 {
                _ = createFolder(name: utilitiesFolderName, members: utilities, at: .app(utilities[0]))
            }
        }
    }

    private mutating func migrate(_ old: String, to app: InstalledApp, details: AppDetails) {
        var updated = details
        updated.originalPath = app.path
        apps.removeValue(forKey: old)
        apps[app.id] = updated
        order = order.map { $0 == .app(old) ? .app(app.id) : $0 }
        for index in folders.indices {
            folders[index].members = folders[index].members.map { $0 == old ? app.id : $0 }
        }
    }

    mutating func normalize() {
        var folderIDs = Set<UUID>()
        var memberIDs = Set<String>()
        let known = Set(apps.keys)
        folders = folders.compactMap { folder in
            guard folderIDs.insert(folder.id).inserted else { return nil }
            var cleaned = folder
            cleaned.members = folder.members.filter { known.contains($0) && memberIDs.insert($0).inserted }
            return cleaned
        }
        var slots = Set<Slot>()
        order = order.filter { slot in
            guard slots.insert(slot).inserted else { return false }
            switch slot {
            case .app(let id): return known.contains(id) && !memberIDs.contains(id)
            case .folder(let id): return folderIDs.contains(id)
            case .empty: return true
            }
        }
        let present = Set(order)
        order += folders.map { Slot.folder($0.id) }.filter { !present.contains($0) }
        let missing = known.subtracting(memberIDs).filter { !present.contains(.app($0)) }
        order += missing.sorted().map(Slot.app)
    }

    func visibleOrder(installed: [String: InstalledApp]) -> [Slot] {
        order.filter { slot in
            if case .app(let id) = slot {
                return installed[id] != nil && apps[id]?.hidden != true
            }
            return true
        }
    }

    mutating func adoptDisplayedOrder(_ displayed: [Slot]) {
        let visible = Set(displayed)
        var sorted = displayed.makeIterator()
        compact()
        // The sorting view omits empty cells and keeps hidden or unavailable apps out of its order.
        order = order.map { visible.contains($0) ? (sorted.next() ?? $0) : $0 }
    }

    mutating func rename(_ id: String, to name: String?) {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != "" else { return }
        apps[id]?.nameOverride = name
    }

    mutating func hide(_ ids: [String], _ value: Bool) {
        for id in ids { apps[id]?.hidden = value }
    }

    @discardableResult
    mutating func createFolder(name: String, members: [String], at anchor: Slot? = nil) -> UUID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<String>()
        let members = members.filter { apps[$0] != nil && seen.insert($0).inserted }
        guard !name.isEmpty else { return nil }
        let folder = AppFolder(name: name, members: [])
        let position = anchor.flatMap { order.firstIndex(of: $0) } ?? order.endIndex
        folders.append(folder)
        order.insert(.folder(folder.id), at: position)
        move(members, into: folder.id)
        return folder.id
    }

    mutating func move(_ ids: [String], into folder: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == folder }) else { return }
        for id in ids where apps[id] != nil && !folders[index].members.contains(id) {
            detach(id)
            folders[index].members.append(id)
        }
    }

    mutating func move(_ ids: [String], to visibleIndex: Int, installed: [String: InstalledApp]) {
        let candidates = ids.filter { apps[$0] != nil }
        let movedSlots = candidates.map(Slot.app)
        for id in candidates { detach(id) }
        let visible = visibleOrder(installed: installed)
        let later = visible.dropFirst(max(0, visibleIndex)).first
        var known = Set<Slot>()
        let unique = movedSlots.filter { known.insert($0).inserted }
        if let later, let index = order.firstIndex(of: later) {
            order.insert(contentsOf: unique, at: index)
        } else {
            let updatedCount = visibleOrder(installed: installed).count
            let spaces = max(0, min(visibleIndex - updatedCount, 96))
            order.append(contentsOf: (0..<spaces).map { _ in .empty(UUID()) })
            order.append(contentsOf: unique)
        }
    }

    mutating func reorder(_ source: Slot, relativeTo target: Slot, after: Bool) {
        guard source != target, let index = order.firstIndex(of: target) else { return }
        if order.indices.contains(index), case .empty = target {
            if let previous = order.firstIndex(of: source) {
                order.swapAt(previous, index)
                return
            }
            if let id = source.applicationID { detach(id) }
            if let destination = order.firstIndex(of: target) { order[destination] = source }
            return
        }
        if let id = source.applicationID { detach(id) }
        order.removeAll { $0 == source }
        guard let position = order.firstIndex(of: target) else { return }
        order.insert(source, at: position + (after ? 1 : 0))
    }

    mutating func reorderMember(_ id: String, before target: String, in folderID: UUID, after: Bool) {
        guard id != target, apps[id] != nil,
              let index = folders.firstIndex(where: { $0.id == folderID }),
              folders[index].members.contains(target) else { return }
        detach(id)
        guard let destination = folders[index].members.firstIndex(of: target) else { return }
        folders[index].members.insert(id, at: destination + (after ? 1 : 0))
    }

    mutating func ungroup(_ id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        let members = folders.remove(at: index).members.map(Slot.app)
        if let position = order.firstIndex(of: .folder(id)) {
            order.replaceSubrange(position...position, with: members)
        } else {
            order.append(contentsOf: members)
        }
    }

    mutating func compact() {
        order.removeAll { if case .empty = $0 { return true }; return false }
    }

    private mutating func detach(_ id: String) {
        order.removeAll { $0 == .app(id) }
        for index in folders.indices { folders[index].members.removeAll { $0 == id } }
    }
}

extension Organization {
    mutating func moveSlot(_ slot: Slot, to index: Int, installed: [String: InstalledApp]) {
        if let id = slot.applicationID {
            move([id], to: index, installed: installed)
            return
        }
        guard case .folder = slot, order.contains(slot) else { return }
        order.removeAll { $0 == slot }
        let next = visibleOrder(installed: installed).dropFirst(max(0, index)).first
        if let next, let destination = order.firstIndex(of: next) {
            order.insert(slot, at: destination)
        } else {
            let padding = max(0, min(index - visibleOrder(installed: installed).count, 96))
            order += (0..<padding).map { _ in .empty(UUID()) }
            order.append(slot)
        }
    }
}
