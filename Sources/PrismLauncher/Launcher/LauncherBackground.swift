import AppKit
import ImageIO
import SwiftUI

struct LauncherBackground: View {
    let preferences: Preferences
    let wallpaper: URL?
    var isPreview = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme
    @State private var artwork: NSImage?

    private var liveGlass: Bool {
        preferences.backdrop == .glass || preferences.blurWallpaper
    }

    private var imageURL: URL? {
        guard !isPreview, !reduceTransparency, wallpaper?.isFileURL == true else { return nil }
        return wallpaper
    }

    private var light: Bool {
        preferences.appearance == .light || (preferences.appearance == .system && scheme == .light)
    }

    private var tint: Color {
        switch preferences.backdropTone {
        case .graphite: Color(red: 0.07, green: 0.08, blue: 0.10)
        case .indigo: Color(red: 0.09, green: 0.13, blue: 0.32)
        case .frost: Color(red: 0.15, green: 0.31, blue: 0.38)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if liveGlass, !reduceTransparency, !isPreview {
                    LauncherGlass(amount: preferences.glass, light: light)
                }
                wallpaperLayer(size: proxy.size)
                    .opacity(liveGlass && !reduceTransparency && !isPreview ? 0.64 * (1 - preferences.glass) : 1)
                Color.black.opacity(light ? 0.24 : 0.32)
                tint.opacity(preferences.tintIntensity * 0.58)

                LinearGradient(colors: [.black.opacity(0.19), .clear, .black.opacity(0.23)],
                               startPoint: .top, endPoint: .bottom)
            }
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: imageURL) {
            artwork = nil
            guard let imageURL else { return }
            let image = await WallpaperCache.shared.image(at: imageURL)
            guard !Task.isCancelled else { return }
            artwork = image.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        }
    }
    @ViewBuilder
    private func wallpaperLayer(size: CGSize) -> some View {
        if !reduceTransparency, let artwork {
            Image(nsImage: artwork).resizable().scaledToFill()
                .frame(width: size.width, height: size.height)
        } else {
            PrismBackdrop(light: light)
                .overlay {
                    if isPreview && liveGlass && !reduceTransparency {
                        Rectangle().fill(.regularMaterial).opacity(preferences.glass * 0.65)
                    }
                }
        }
    }

}

private actor WallpaperCache {
    static let shared = WallpaperCache()

    private var url: URL?
    private var original: CGImage?

    func image(at url: URL) -> CGImage? {
        if self.url == url, let original { return original }
        self.url = url
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            original = nil
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2600,
            kCGImageSourceShouldCacheImmediately: true
        ]
        original = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        return original
    }
}

struct PrismBackdrop: View {
    let light: Bool

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.09, green: 0.15, blue: 0.30),
                                    Color(red: 0.038, green: 0.055, blue: 0.13)],
                           startPoint: .topTrailing, endPoint: .bottomLeading)
            RadialGradient(colors: [Color(red: 0.20, green: 0.35, blue: 0.59).opacity(light ? 0.82 : 0.53), .clear],
                           center: UnitPoint(x: 0.24, y: 0.04), startRadius: 20, endRadius: 700)
            RadialGradient(colors: [Color(red: 0.10, green: 0.34, blue: 0.41).opacity(0.48), .clear],
                           center: UnitPoint(x: 0.91, y: 0.94), startRadius: 10, endRadius: 570)
        }
    }
}

private struct LauncherGlass: NSViewRepresentable {
    let amount: Double
    let light: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = VibrantBackdrop()
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        let material: NSVisualEffectView.Material = amount < 0.5 ? .hudWindow : .popover
        if view.material != material { view.material = material }
        let appearance: NSAppearance.Name = light && amount >= 0.52 ? .aqua : .darkAqua
        if view.appearance?.name != appearance { view.appearance = NSAppearance(named: appearance) }
    }
}

private final class VibrantBackdrop: NSVisualEffectView {
    override var allowsVibrancy: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct GlassPanel: View {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if !reduceTransparency { shape.fill(.regularMaterial) }
            shape.fill(Color(red: 0.08, green: 0.115, blue: 0.19).opacity(reduceTransparency ? 1 : 0.68))
            shape.strokeBorder(.white.opacity(0.20), lineWidth: 1)
        }.allowsHitTesting(false)
    }
}


struct LauncherSearchSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let focused: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular.tint(.black.opacity(0.20)), in: Capsule())
                .overlay {
                    if focused { Capsule().strokeBorder(.white.opacity(0.48), lineWidth: 1) }
                }
                .environment(\.colorScheme, .dark)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content.background {
            Capsule().fill(reduceTransparency ? Color(red: 0.12, green: 0.17, blue: 0.26)
                           : .white.opacity(focused ? 0.17 : 0.11))
            Capsule().strokeBorder(.white.opacity(focused ? 0.46 : 0.19), lineWidth: 1)
        }
    }
}
