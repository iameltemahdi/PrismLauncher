import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AdvancedSettings: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var controller: AppController
    @State private var repository = ""
    @State private var repositoryError = false

    var body: some View {
        Form {
            Section("Discovery Sources") {
                ForEach(ApplicationDiscovery.defaults, id: \.self) { path in
                    source(path, custom: false)
                }
                ForEach(model.preferences.sources, id: \.self) { path in
                    source(path, custom: true)
                }
                HStack {
                    Button("Add Folder…") { addFolder() }
                    Button("Rescan Sources") { model.refresh() }
                    Spacer()
                    if model.scanning { ProgressView().controlSize(.small) }
                }
            }
            Section("Configuration") {
                if let issue = model.persistenceIssue {
                    Text(issue).font(.caption).foregroundStyle(.orange)
                }
                HStack {
                    Button("Export Backup…") { exportBackup(layoutOnly: false) }
                    Button("Restore Backup…") { importBackup(layoutOnly: false) }
                }
                HStack {
                    Button("Export Layout…") { exportBackup(layoutOnly: true) }
                    Button("Import Layout…") { importBackup(layoutOnly: true) }
                }
                HStack {
                    Button("Reset Settings…") {
                        controller.confirmation(String(localized: "Reset Settings?"),
                            details: String(localized: "This resets PrismLauncher preferences. Your application organization and macOS login item are kept."),
                            verb: String(localized: "Reset Settings")) { model.resetPreferences() }
                    }
                    Button("Reset Layout…") {
                        controller.confirmation(String(localized: "Reset Layout?"),
                            details: String(localized: "This clears folders, custom names, hidden states, and manual ordering."),
                            verb: String(localized: "Reset Layout")) { model.resetLayout() }
                    }
                }
            }
            Section("Updates") {
                LabeledContent("GitHub Repository") {
                    HStack {
                        TextField("owner/repository", text: $repository).labelsHidden()
                            .accessibilityLabel(Text("GitHub Repository"))
                            .onSubmit { saveRepository() }
                        Button("Save") { saveRepository() }
                    }.frame(maxWidth: 285)
                }
                Text(repositoryError ? "Enter a public GitHub repository as owner/repository."
                     : "PrismLauncher contacts GitHub only when you check for an update.")
                    .font(.caption).foregroundStyle(repositoryError ? Color.red : .secondary)
            }
            Section("Diagnostics and Permissions") {
                LabeledContent("Global Shortcut", value: controller.hotkeyStatus)
                LabeledContent("Applications Found", value: model.applications.count.formatted())
                LabeledContent("Configuration Format", value: LauncherState.currentVersion.formatted())
                Button("Clear Icon Cache") { model.clearIcons() }
                Button("Open Login Items Settings") { controller.openLoginSettings() }
                Text("PrismLauncher uses macOS file permissions for discovery and moving selected bundles to Trash.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
            .onAppear { repository = model.preferences.releaseRepository }
            .onChange(of: model.preferences.releaseRepository) { repository = model.preferences.releaseRepository }
    }

    private func source(_ path: String, custom: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(path).font(.caption.monospaced()).textSelection(.enabled).lineLimit(2)
                if model.unavailableSources.contains(path) {
                    Text("Unavailable or access denied").font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            if custom {
                Button { model.preference(\.sources, model.preferences.sources.filter { $0 != path }) } label: {
                    Image(systemName: "minus.circle")
                }.buttonStyle(.plain).accessibilityLabel(Text("Remove Source"))
            }
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Add Folder")
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window) { if $0 == .OK { addChosenSource(panel.url) } }
        } else { panel.begin { if $0 == .OK { addChosenSource(panel.url) } } }
    }

    private func addChosenSource(_ url: URL?) {
        guard let url else { return }
        if !model.addSource(url) {
            controller.message(String(localized: "Cannot Add Folder"), details: String(localized: "Select a folder containing applications."))
        }
    }

    private func exportBackup(layoutOnly: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = layoutOnly ? "PrismLauncher-layout.json" : "PrismLauncher-backup.json"
        let completion: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            var state = model.snapshot()
            if layoutOnly { state.preferences = Preferences() }
            Task { @MainActor in
                do { _ = try await Task.detached(priority: .utility) { try StateFile(url: url).write(state) }.value }
                catch { controller.message(String(localized: "Could Not Export"), details: error.localizedDescription) }
            }
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: completion) }
        else { panel.begin(completionHandler: completion) }
    }

    private func importBackup(layoutOnly: Bool) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        let completion: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    let imported = try await Task.detached(priority: .utility) { try StateFile(url: url).read() }.value
                    controller.confirmation(layoutOnly ? String(localized: "Replace Launcher Layout?") : String(localized: "Restore Configuration?"),
                        details: layoutOnly ? String(localized: "This replaces your current application organization.")
                            : String(localized: "This replaces your current settings and application organization."),
                        verb: String(localized: "Replace")) {
                            var state = imported
                            if layoutOnly { state.preferences = model.preferences }
                            model.restore(state)
                        }
                } catch { controller.message(String(localized: "Could Not Import"), details: error.localizedDescription) }
            }
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: completion) }
        else { panel.begin(completionHandler: completion) }
    }

    private func saveRepository() {
        let value = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        repositoryError = !value.isEmpty && !ReleaseVersion.validRepository(value)
        if !repositoryError { model.preference(\.releaseRepository, value) }
    }
}

struct AboutSettings: View {
    @ObservedObject var controller: AppController

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(nsImage: controller.brandImage).resizable().scaledToFit().frame(width: 106, height: 106)
                    .accessibilityHidden(true)
                Text("PrismLauncher").font(.title2.weight(.semibold))
                Text("Version \(controller.version) (\(controller.build))")
                    .font(.callout).foregroundStyle(.secondary)
                Text("Native application launcher for macOS 14 and later.")
                    .font(.callout).foregroundStyle(.secondary)
                Text("© 2026 El Mahdi Tebba · MIT License").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Read License") {
                        if let url = Bundle.main.url(forResource: "MIT-License", withExtension: "txt") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    if ReleaseVersion.validRepository(controller.repository),
                       let url = URL(string: "https://github.com/\(controller.repository)") {
                        Link("Source on GitHub", destination: url)
                    }
                    Button("Check for Update…") { controller.checkForUpdates() }
                        .disabled(controller.checkingUpdates)
                }.padding(.top, 5)
                if controller.checkingUpdates { ProgressView().controlSize(.small) }
                if !controller.updateStatus.isEmpty {
                    Text(controller.updateStatus).font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(30)
        }
    }
}
