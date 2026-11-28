import AppKit
import ServiceManagement
import SwiftUI

enum SettingsTab: String, CaseIterable {
    case general, interface, apps, advanced, about

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .interface: String(localized: "Interface")
        case .apps: String(localized: "Apps")
        case .advanced: String(localized: "Advanced")
        case .about: String(localized: "About")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .interface: "rectangle.3.group"
        case .apps: "square.grid.2x2"
        case .advanced: "slider.horizontal.3"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var controller: AppController

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(SettingsTab.allCases, id: \.self) { tab in
                    Button {
                        if controller.recording { controller.cancelRecording() }
                        controller.settingsTab = tab
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: tab.symbol).font(.system(size: 19, weight: .medium))
                            Text(tab.title).font(.system(size: 11, weight: .medium))
                        }
                        .frame(width: 75, height: 53)
                        .foregroundStyle(controller.settingsTab == tab ? Color.accentColor : Color.secondary)
                        .background {
                            if controller.settingsTab == tab {
                                RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.10))
                            }
                        }
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityAddTraits(controller.settingsTab == tab ? .isSelected : [])
                }
            }
            .padding(.vertical, 10)
            Divider()
            Group {
                switch controller.settingsTab {
                case .general: GeneralSettings(model: model, controller: controller)
                case .interface: InterfaceSettings(model: model, controller: controller)
                case .apps: AppsSettings(model: model, controller: controller)
                case .advanced: AdvancedSettings(model: model, controller: controller)
                case .about: AboutSettings(controller: controller)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

extension LauncherModel {
    func binding<Value>(_ keyPath: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(get: { self.preferences[keyPath: keyPath] }, set: { self.preference(keyPath, $0) })
    }
}

struct GeneralSettings: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var controller: AppController

    var body: some View {
        Form {
            Section("Launch") {
                Toggle("Start at Login", isOn: Binding(
                    get: { controller.loginStatus == .enabled || controller.loginStatus == .requiresApproval },
                    set: controller.setLoginItem
                ))
                if controller.loginStatus == .requiresApproval {
                    Button("Open Login Items Settings") { controller.openLoginSettings() }
                }
                LabeledContent("Hotkey") {
                    HStack {
                        Button(controller.recording ? String(localized: "Press a shortcut…")
                               : model.preferences.shortcut?.display ?? String(localized: "Record Shortcut…")) {
                            controller.beginRecording()
                        }
                        if model.preferences.shortcut != nil {
                            Button { controller.clearShortcut() } label: {
                                Image(systemName: "xmark.circle").foregroundStyle(.secondary)
                            }.buttonStyle(.plain).accessibilityLabel(Text("Clear Shortcut"))
                        }
                    }
                }
                Text(controller.recordingError ?? (controller.recording
                     ? String(localized: "Press Escape to cancel recording.") : controller.hotkeyStatus))
                    .font(.caption).foregroundStyle(controller.recordingError == nil ? Color.secondary : Color.red)
                Toggle("System F4 Key", isOn: model.binding(\.enableF4))
                if model.preferences.enableF4 { Text(controller.f4Status).font(.caption).foregroundStyle(.secondary) }
                Picker("Trackpad", selection: model.binding(\.pinch)) {
                    ForEach(Pinch.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Text(controller.gestureStatus).font(.caption).foregroundStyle(.secondary)
                Picker("Hot Corner", selection: Binding(get: { model.preferences.hotCorner ?? .off },
                                                        set: { model.preference(\.hotCorner, $0) })) {
                    ForEach(HotCorner.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if model.preferences.hotCorner != nil, model.preferences.hotCorner != .some(.off) {
                    Text(controller.cornerStatus).font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Close Launcher after Opening an App", isOn: model.binding(\.closeOnLaunch))
            }
            Section("Appearance") {
                Toggle("Show Menu Bar Icon", isOn: model.binding(\.showMenuBar))
                Picker("Appearance", selection: model.binding(\.appearance)) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                LabeledContent("App Icon") {
                    HStack(spacing: 9) {
                        ForEach(IconStyle.allCases, id: \.self) { style in
                            Button { model.preference(\.iconStyle, style) } label: {
                                Image(nsImage: NSImage(named: style.asset) ?? controller.brandImage)
                                    .resizable().scaledToFit().frame(width: 43, height: 43).padding(3)
                                    .background {
                                        if model.preferences.iconStyle == style {
                                            RoundedRectangle(cornerRadius: 9).fill(Color.accentColor.opacity(0.18))
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .help(style.title)
                            .accessibilityLabel(Text(style.title))
                            .accessibilityAddTraits(model.preferences.iconStyle == style ? .isSelected : [])
                        }
                    }
                }
            }
        }.formStyle(.grouped)
    }
}

struct InterfaceSettings: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var controller: AppController

    var body: some View {
        Form {
            Section("Preview") {
                InterfacePreview(preferences: model.preferences, model: model)
            }
            Section("Layout") {
                Picker("Sort By", selection: model.binding(\.sort)) {
                    ForEach(SortMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if model.preferences.sort != .custom {
                    Picker("Sort Direction", selection: model.binding(\.ascending)) {
                        Text("Ascending").tag(true)
                        Text("Descending").tag(false)
                    }
                }
                Picker("Browsing Style", selection: model.binding(\.browsing)) {
                    ForEach(Browsing.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                LabeledContent("Icon Grid") {
                    HStack(spacing: 8) {
                        gridValue(\.columns, range: Preferences.columnRange, label: "Columns")
                        Text("×").foregroundStyle(.secondary)
                        gridValue(\.rows, range: Preferences.rowRange, label: "Rows")
                    }
                }
                LabeledContent("Grid Presets") {
                    Menu("Choose Preset") {
                        Button("Classic (7 × 5)") { applyGrid(7, 5) }
                        Button("Wide (9 × 5)") { applyGrid(9, 5) }
                        Button("Large Icons (5 × 4)") { applyGrid(5, 4) }
                    }.fixedSize()
                }
                LabeledContent("Spacing Presets") {
                    Menu("Choose Preset") {
                        Button("Compact") { applySpacing(5, 4) }
                        Button("Balanced") { applySpacing(12, 8) }
                        Button("Spacious") { applySpacing(28, 18) }
                    }.fixedSize()
                }
                LabeledContent("Fill Empty Slots") {
                    Button("Reorganize") { controller.reorganizeLayout() }
                }
                Text("Moves apps forward to fill empty slots based on the current row and column layout.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Background") {
                Picker("Type", selection: model.binding(\.backdrop)) {
                    ForEach(Backdrop.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if model.preferences.backdrop == .wallpaper {
                    Toggle("Blur Behind Launcher", isOn: model.binding(\.blurWallpaper))
                }
                if model.preferences.backdrop == .glass || model.preferences.blurWallpaper {
                    Slider(value: model.binding(\.glass), in: 0...1) { Text("Blur Strength") }
                }
                Picker("Glass Tint", selection: model.binding(\.backdropTone)) {
                    Text("Graphite").tag(BackdropTone.graphite)
                    Text("Indigo").tag(BackdropTone.indigo)
                    Text("Frost").tag(BackdropTone.frost)
                }
                Slider(value: model.binding(\.tintIntensity), in: 0...1) { Text("Tint Intensity") }
                LabeledContent("Appearance Presets") {
                    Menu("Choose Preset") {
                        Button("Midnight") { applyLook(.dark, .indigo, blur: 0.78, tint: 0.54) }
                        Button("Graphite") { applyLook(.dark, .graphite, blur: 0.48, tint: 0.32) }
                        Button("Frosted") { applyLook(.light, .frost, blur: 0.68, tint: 0.28) }
                    }.fixedSize()
                }
            }
            Section("Icons and Labels") {
                Slider(value: model.binding(\.iconSize), in: 42...116, step: 1) { Text("Icon Size") }
                Toggle("Show Labels", isOn: model.binding(\.showLabels))
                if model.preferences.showLabels {
                    Slider(value: model.binding(\.labelSize), in: 10...20, step: 1) { Text("Label Size") }
                }
                Slider(value: model.binding(\.horizontalSpacing), in: 0...36, step: 1) { Text("Horizontal Spacing") }
                Slider(value: model.binding(\.verticalSpacing), in: 0...24, step: 1) { Text("Vertical Spacing") }
                Picker("Grid Alignment", selection: model.binding(\.gridAlignment)) {
                    Text("Centered").tag(GridAlignment.centered)
                    Text("Leading").tag(GridAlignment.start)
                }
            }
            Section("Motion") {
                Toggle("Animate Transitions", isOn: model.binding(\.animations))
                LabeledContent("Speed") {
                    HStack(spacing: 8) {
                        Slider(value: model.binding(\.animationSpeed), in: 0.6...1.5, step: 0.1)
                            .labelsHidden()
                            .accessibilityLabel(Text("Animation Speed"))
                            .frame(width: 135)
                        Text(model.preferences.animationSpeed, format: .number.precision(.fractionLength(1)))
                            .monospacedDigit()
                        Text("×").accessibilityHidden(true)
                    }
                    .disabled(!model.preferences.animations)
                }
            }
        }.formStyle(.grouped)
    }

    private func gridValue(_ key: WritableKeyPath<Preferences, Int>, range: ClosedRange<Int>,
                           label: LocalizedStringKey) -> some View {
        HStack(spacing: 3) {
            TextField(label, value: model.binding(key), format: .number)
                .labelsHidden().frame(width: 31).multilineTextAlignment(.trailing)
                .accessibilityLabel(Text(label))
            Stepper(label, value: model.binding(key), in: range).labelsHidden()
                .accessibilityLabel(Text(label))
        }
    }

    private func applyGrid(_ columns: Int, _ rows: Int) {
        model.editPreferences {
            $0.columns = columns
            $0.rows = rows
        }
    }

    private func applySpacing(_ horizontal: Double, _ vertical: Double) {
        model.editPreferences {
            $0.horizontalSpacing = horizontal
            $0.verticalSpacing = vertical
        }
    }

    private func applyLook(_ appearance: Appearance, _ tone: BackdropTone, blur: Double, tint: Double) {
        model.editPreferences {
            $0.appearance = appearance
            $0.backdrop = .glass
            $0.backdropTone = tone
            $0.glass = blur
            $0.tintIntensity = tint
        }
    }
}

private struct InterfacePreview: View {
    let preferences: Preferences
    let model: LauncherModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shifted = false

    var body: some View {
        let iconSize = preferences.iconSize * 0.38
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        let samples = Array(model.applications.prefix(3))
        VStack(spacing: 7 + preferences.verticalSpacing * 0.25) {
            Capsule().fill(.white.opacity(0.22)).frame(width: 68, height: 10)
                .accessibilityHidden(true)
            HStack(alignment: .top, spacing: 10 + preferences.horizontalSpacing * 0.65) {
                ForEach(samples) { app in
                    VStack(spacing: 4) {
                        ApplicationIcon(model: model, app: app, size: iconSize).equatable()
                            .frame(width: iconSize, height: iconSize)
                        if preferences.showLabels {
                            Text(model.name(app)).lineLimit(1)
                                .font(.system(size: preferences.labelSize * 0.75, weight: .medium))
                        }
                    }
                    .frame(width: 50)
                }
            }
            .offset(x: shifted ? 8 : -8)
            .frame(maxWidth: .infinity, minHeight: 53,
                   alignment: preferences.gridAlignment == .start ? .leading : .center)
            .padding(.horizontal, 16)
        }
        .accessibilityHidden(true)
        .frame(maxWidth: .infinity, minHeight: 94)
        .foregroundStyle(.white)
        .background { LauncherBackground(preferences: preferences, wallpaper: nil, isPreview: true) }
        .clipShape(shape)
        .overlay(alignment: .bottomTrailing) {
            Button {
                let motion = LauncherMotion(preferences: preferences, reduceMotion: reduceMotion)
                withAnimation(motion.animation(.page)) { shifted.toggle() }
            } label: {
                Image(systemName: "play.circle")
                    .foregroundStyle(.white)
                    .padding(7)
            }
            .buttonStyle(.plain)
            .help(Text("Preview Motion"))
            .accessibilityLabel(Text("Preview Motion"))
        }
    }
}

extension AppController {
    func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }
}
