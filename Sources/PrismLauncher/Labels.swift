import Foundation

extension RemovalProblem: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .protected: String(localized: "This application is protected or outside the configured application folders.")
        case .missing: String(localized: "The application is no longer at its recorded location. Refresh the application list.")
        case .permission: String(localized: "macOS denied permission to move this application to Trash.")
        }
    }
}

extension StateError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidStructure: String(localized: "This file does not contain a PrismLauncher configuration.")
        case .tooLarge: String(localized: "The configuration exceeds the 20 MB limit.")
        case .unsupportedVersion(let version): String(localized: "Configuration version \(version) is unsupported.")
        }
    }
}

extension SortMode {
    var title: String {
        switch self {
        case .custom: String(localized: "Custom")
        case .name: String(localized: "Name")
        case .added: String(localized: "Date Added")
        case .opened: String(localized: "Date Last Opened")
        }
    }
}

extension Browsing {
    var title: String {
        self == .paged ? String(localized: "Paged") : String(localized: "Scroll")
    }
}

extension Backdrop {
    var title: String {
        self == .wallpaper ? String(localized: "System Wallpaper") : String(localized: "Glass Effect")
    }
}

extension Appearance {
    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }
}

extension IconStyle {
    var title: String {
        switch self {
        case .prism: String(localized: "Prism Rocket")
        case .cobalt: String(localized: "Cobalt Prism")
        case .spectrum: String(localized: "Spectrum")
        case .rocket: String(localized: "Orbital")
        }
    }

    var asset: String {
        switch self {
        case .prism: "PrismIcon"
        case .cobalt: "CobaltIcon"
        case .spectrum: "SpectrumIcon"
        case .rocket: "OrbitalIcon"
        }
    }
}
