import AppKit
import SwiftUI

struct AppsSettings: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var controller: AppController
    @State private var query = ""
    @State private var filter = AppFilter.all
    @State private var selection = Set<String>()

    private enum AppFilter: CaseIterable { case all, visible, hidden }
    private var results: [InstalledApp] {
        model.search(query, includeHidden: true).filter { app in
            switch filter {
            case .all: true
            case .visible: !model.isHidden(app.id)
            case .hidden: model.isHidden(app.id)
            }
        }
    }
    private var selected: [InstalledApp] { results.filter { selection.contains($0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Search Applications", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(Text("Search Applications"))
                Picker("Filter Apps", selection: $filter) {
                    Text("All").tag(AppFilter.all)
                    Text("Visible").tag(AppFilter.visible)
                    Text("Hidden").tag(AppFilter.hidden)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Button { model.refresh() } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help(Text("Refresh Applications"))
                .accessibilityLabel(Text("Refresh Applications"))
            }
            .padding(14)
            Divider()
            HSplitView {
                VStack(spacing: 0) {
                    if results.isEmpty {
                        if model.scanning {
                            ProgressView().controlSize(.small)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            Text("No Applications Found").foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    } else {
                        List(results, selection: $selection) { app in
                            HStack(spacing: 8) {
                                ApplicationIcon(model: model, app: app, size: 28)
                                Text(model.name(app)).lineLimit(1)
                                Spacer(minLength: 0)
                                if model.isHidden(app.id) {
                                    Image(systemName: "eye.slash").foregroundStyle(.secondary)
                                        .accessibilityLabel(Text("Hidden"))
                                }
                            }.tag(app.id)
                        }.listStyle(.inset)
                    }
                }.frame(minWidth: 230)
                ScrollView {
                    if selected.count == 1, let app = selected.first {
                        details(app)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(selected.isEmpty ? "Select an Application" : "\(selected.count) Applications Selected")
                                .font(.headline)
                            if !selected.isEmpty { batchActions(selected) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    }
                }.frame(minWidth: 245)
            }
            Divider()
            HStack {
                Text("\(results.count) applications")
                if model.scanning { ProgressView().controlSize(.small) }
                Spacer()
                if !model.unavailableSources.isEmpty {
                    Label("Some sources are unavailable", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.orange)
                }
            }.font(.caption).foregroundStyle(.secondary).padding(10)
        }
        .onChange(of: query) { selection.removeAll() }
        .onChange(of: filter) { selection.removeAll() }
    }

    private func details(_ app: InstalledApp) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 11) {
                ApplicationIcon(model: model, app: app, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.name(app)).font(.headline)
                    if let version = app.version { Text("Version \(version)").font(.caption).foregroundStyle(.secondary) }
                }
            }
            Text(app.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            if let identifier = app.bundleID {
                Text(identifier).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if let folder = model.state.organization.folder(containing: app.id) {
                LabeledContent("Folder", value: folder.name).font(.caption)
            }
            Divider()
            Toggle("Show in Launcher", isOn: Binding(
                get: { !model.isHidden(app.id) }, set: { model.hide([app.id], !$0) }))
            HStack {
                Button("Rename…") { controller.promptRename(app) }
                Button("Show in Finder") { model.reveal(app) }
            }
            Button("Open") { model.launch(app) }
            Button("Review for Removal…") { controller.showRemoval([app]) }
                .disabled(app.path.hasPrefix("/System/"))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
    }

    private func batchActions(_ apps: [InstalledApp]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("Restore Selected") { model.hide(apps.map(\.id), false) }
            Button("Hide Selected") { model.hide(apps.map(\.id), true) }
            Menu("Move Selected to Folder") {
                Button("New Folder…") { controller.promptNewFolder(members: apps.map(\.id)) }
                ForEach(model.state.organization.folders) { folder in
                    Button(folder.name) { model.editOrganization { $0.move(apps.map(\.id), into: folder.id) } }
                }
                Button("Main Launcher") {
                    model.editOrganization { $0.move(apps.map(\.id), to: model.slots.count, installed: model.installed) }
                }
            }.fixedSize()
            Button("Review Selected for Removal…") { controller.showRemoval(apps) }
        }
    }
}
