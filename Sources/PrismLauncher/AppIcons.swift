import AppKit

@MainActor
final class AppIcons {
    private let cache = NSCache<NSString, NSImage>()
    private let queue = DispatchQueue(label: "PrismLauncher.IconCache", qos: .userInitiated)
    private var pending = [String: Task<NSImage, Never>]()
    private var revision = 0
    private var prefetchTask: Task<Void, Never>?

    init() {
        cache.countLimit = 250
        cache.totalCostLimit = 56 * 1024 * 1024
    }

    private func cacheKey(for app: InstalledApp) -> String {
        "\(revision)|\(app.path)|\(app.modified?.timeIntervalSince1970 ?? 0)"
    }

    func cachedImage(for app: InstalledApp) -> NSImage? {
        cache.object(forKey: cacheKey(for: app) as NSString)
    }

    func prefetch(_ apps: [InstalledApp]) {
        prefetchTask?.cancel()
        prefetchTask = Task(priority: .utility) { [weak self] in
            for app in apps {
                guard let self, !Task.isCancelled else { return }
                _ = await self.image(for: app)
            }
        }
    }

    func cancelPrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
    }

    func image(for app: InstalledApp) async -> NSImage {
        let revision = self.revision
        let key = cacheKey(for: app)
        if let image = cache.object(forKey: key as NSString) { return image }
        if let task = pending[key] { return await task.value }

        let task = Task<NSImage, Never> {
            let image = await withCheckedContinuation { continuation in
                queue.async {
                    let rendered = autoreleasepool { Self.renderIcon(for: app.path) }
                    continuation.resume(returning: rendered)
                }
            }
            if self.revision == revision {
                cache.setObject(image, forKey: key as NSString, cost: 256 * 256 * 4)
            }
            pending[key] = nil
            return image
        }
        pending[key] = task
        return await task.value
    }

    func clear() {
        cancelPrefetch()
        revision += 1
        cache.removeAllObjects()
    }

    private nonisolated static func renderIcon(for path: String) -> NSImage {
        let original = NSWorkspace.shared.icon(forFile: path)
        let pixels = 256
        var requested = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        guard let source = original.cgImage(forProposedRect: &requested, context: nil, hints: nil),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return original }
        let extent = CGFloat(pixels)
        let factor = extent / CGFloat(max(source.width, source.height))
        let width = CGFloat(source.width) * factor
        let height = CGFloat(source.height) * factor
        let fitted = CGRect(x: (extent - width) / 2, y: (extent - height) / 2, width: width, height: height)
        context.interpolationQuality = .high
        context.draw(source, in: fitted)
        guard let output = context.makeImage() else { return original }
        let size = NSSize(width: 128, height: 128)
        let representation = NSBitmapImageRep(cgImage: output)
        representation.size = size
        let image = NSImage(size: size)
        image.addRepresentation(representation)
        return image
    }
}
