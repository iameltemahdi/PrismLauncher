import Foundation

struct AppSelection: Equatable {
    private(set) var ids: Set<String> = []
    private var anchor: String?
    private var rangeBase: Set<String>?

    mutating func clear(anchor: String? = nil) {
        ids.removeAll()
        self.anchor = anchor
        rangeBase = nil
    }

    mutating func toggle(_ id: String) {
        if !ids.insert(id).inserted { ids.remove(id) }
        anchor = id
        rangeBase = nil
    }

    mutating func extend(to id: String, in slots: [Slot], startingAt start: String? = nil) {
        let applications = slots.compactMap(\.applicationID)
        guard let target = applications.firstIndex(of: id) else { return }
        let origin = (anchor ?? start).flatMap { applications.firstIndex(of: $0) } ?? target
        if rangeBase == nil { rangeBase = ids }
        anchor = applications[origin]
        ids = (rangeBase ?? []).union(applications[min(origin, target)...max(origin, target)])
    }

    mutating func selectAll(in slots: [Slot]) {
        let applications = slots.compactMap(\.applicationID)
        ids = Set(applications)
        anchor = applications.first
        rangeBase = nil
    }
}
