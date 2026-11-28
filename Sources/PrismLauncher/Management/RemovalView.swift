import AppKit
import SwiftUI

@MainActor
final class RemovalSession: ObservableObject {
    struct Item: Identifiable {
        let app: InstalledApp
        var id: String { app.id }
        var bytes: Int64?
        var checking = true
        var restriction: RemovalProblem?
        var error: String?
        var trashed = false
        var selectable: Bool { !checking && restriction == nil && !trashed }
    }

    @Published private(set) var items: [Item]
    @Published var selected = Set<String>()
    @Published private(set) var moving = false
    private let roots: [String]
    private let ownPath = Bundle.main.bundleURL.resolvingSymlinksInPath().path

    init(apps: [InstalledApp], roots: [String]) {
        items = apps.map { Item(app: $0) }
        self.roots = roots
    }

    var available: Set<String> { Set(items.filter(\.selectable).map(\.id)) }
    var unresolvedSelection: [Item] { items.filter { selected.contains($0.id) && $0.selectable } }
    var checking: Bool { items.contains(where: \.checking) }

    func inspect() async {
        for (index, item) in items.enumerated() where item.checking {
            let app = item.app
            let paths = roots
            let path = ownPath
            let details = await Task.detached(priority: .utility) {
                (AppRemoval.eligibility(app, ownPath: path, roots: paths), AppRemoval.size(app))
            }.value
            guard !Task.isCancelled else { return }
            items[index].restriction = details.0
            items[index].bytes = details.1
            items[index].checking = false
            if details.0 == nil { selected.insert(app.id) }
        }
    }

    func moveToTrash() async -> Bool {
        guard !moving, !unresolvedSelection.isEmpty else { return false }
        moving = true
        defer { moving = false }
        let paths = roots
        let path = ownPath
        let ids = Set(unresolvedSelection.map(\.id))
        for index in items.indices where ids.contains(items[index].id) {
            let app = items[index].app
            let result = await Task.detached(priority: .userInitiated) {
                Result { try AppRemoval.trash(app, ownPath: path, roots: paths) }
            }.value
            switch result {
            case .success:
                items[index].trashed = true
                items[index].error = nil
                selected.remove(app.id)
            case .failure(let error):
                items[index].error = error.localizedDescription
                if let problem = error as? RemovalProblem { items[index].restriction = problem }
            }
        }
        return !items.contains { $0.error != nil || $0.restriction != nil } && items.contains(where: \.trashed)
    }
}

struct RemovalView: View {
    @ObservedObject var session: RemovalSession
    @ObservedObject var controller: AppController
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 13) {
                if let app = session.items.first?.app {
                    ApplicationIcon(model: controller.model, app: app, size: 48)
                }
                VStack(alignment: .leading, spacing: 3) {
                    if session.items.count == 1, let app = session.items.first?.app {
                        Text(controller.model.name(app)).font(.headline)
                    } else { Text("Review Applications for Removal").font(.headline) }
                    Text("Selected application bundles will be moved to Trash.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            List {
                ForEach(session.items) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Toggle(isOn: Binding(get: { session.selected.contains(item.id) }, set: {
                                if $0 { session.selected.insert(item.id) } else { session.selected.remove(item.id) }
                            })) {
                                Text(controller.model.name(item.app)).font(.callout.weight(.medium))
                            }.toggleStyle(.checkbox).disabled(!item.selectable || session.moving)
                            Spacer()
                            if item.checking {
                                ProgressView().controlSize(.small).accessibilityLabel(Text("Calculating Size"))
                            } else if item.trashed {
                                Label("In Trash", systemImage: "checkmark").font(.caption)
                            } else if let bytes = item.bytes {
                                Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                                    .font(.caption).foregroundStyle(.secondary)
                            } else { Text("Size unavailable").font(.caption).foregroundStyle(.secondary) }
                        }
                        Text(item.app.path).font(.caption).foregroundStyle(.secondary)
                            .textSelection(.enabled).lineLimit(2)
                        if let error = item.error ?? item.restriction?.localizedDescription {
                            Text(error).font(.caption).foregroundStyle(.orange)
                            Button("Show in Finder") { controller.model.reveal(item.app) }.controlSize(.small)
                        }
                    }.padding(.vertical, 4)
                }
            }.listStyle(.inset)
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.secondary.opacity(0.18)) }
            HStack {
                Toggle("All", isOn: Binding(
                    get: { !session.available.isEmpty && session.selected == session.available },
                    set: { session.selected = $0 ? session.available : [] }
                )).toggleStyle(.checkbox).disabled(session.available.isEmpty || session.moving)
                Spacer()
                if session.moving { ProgressView().controlSize(.small).accessibilityLabel(Text("Moving to Trash")) }
                Button(session.items.contains(where: \.trashed) ? "Done" : "Cancel", action: close)
                    .keyboardShortcut(.cancelAction).disabled(session.moving)
                Button("Move to Trash", role: .destructive) { confirm() }
                    .disabled(session.moving || session.checking || session.unresolvedSelection.isEmpty)
            }
        }
        .padding(21)
        .frame(minWidth: 568, minHeight: 408)
        .task { await session.inspect() }
    }

    private func confirm() {
        let names = session.unresolvedSelection.map { controller.model.name($0.app) }
            .formatted(.list(type: .and))
        controller.confirmation(String(localized: "Move to Trash?"),
            details: String(localized: "\(names) will be moved to Trash. Application support files and other data are kept."),
            verb: String(localized: "Move to Trash")) {
                Task {
                    let complete = await session.moveToTrash()
                    if session.items.contains(where: \.trashed) { controller.model.refresh() }
                    if complete { close() }
                }
            }
    }
}
