import Foundation
import AppKit

class IconCacheService {
    static let shared = IconCacheService()

    private let memoryCache = NSCache<NSString, NSImage>()
    private let diskCacheURL: URL
    private let cacheQueue = DispatchQueue(label: "IconCacheQueue", qos: .utility)
    private let dbManager = DatabaseManager.shared

    private init() {
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        diskCacheURL = cacheDir.appendingPathComponent("LaunchpadPlus/Icons")

        if !FileManager.default.fileExists(atPath: diskCacheURL.path) {
            try? FileManager.default.createDirectory(at: diskCacheURL, withIntermediateDirectories: true)
        }

        memoryCache.countLimit = 200
        memoryCache.totalCostLimit = 50 * 1024 * 1024
    }

    func getIcon(for app: AppInfo, size: NSSize = NSSize(width: 64, height: 64)) -> NSImage? {
        let cacheKey = "\(app.bundleIdentifier)_\(Int(size.width))x\(Int(size.height))" as NSString

        if let cachedIcon = memoryCache.object(forKey: cacheKey) {
            return cachedIcon
        }

        if let fileName = dbManager.getIconCacheFileName(bundleIdentifier: app.bundleIdentifier, size: CGSize(width: size.width, height: size.height)),
           let diskCached = loadFromDiskCache(fileName: fileName) {
            memoryCache.setObject(diskCached, forKey: cacheKey)
            return diskCached
        }

        let icon = NSWorkspace.shared.icon(forFile: app.url.path)
        let resized = resizeImage(icon, to: size)

        memoryCache.setObject(resized, forKey: cacheKey)

        saveToDiskCache(resized, bundleIdentifier: app.bundleIdentifier, size: size)

        return resized
    }

    func getIconAsync(for app: AppInfo, size: NSSize = NSSize(width: 64, height: 64), completion: @escaping (NSImage?) -> Void) {
        let cacheKey = "\(app.bundleIdentifier)_\(Int(size.width))x\(Int(size.height))" as NSString

        if let cachedIcon = memoryCache.object(forKey: cacheKey) {
            completion(cachedIcon)
            return
        }

        cacheQueue.async { [weak self] in
            guard let self = self else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            if let fileName = self.dbManager.getIconCacheFileName(bundleIdentifier: app.bundleIdentifier, size: CGSize(width: size.width, height: size.height)),
               let diskCached = self.loadFromDiskCache(fileName: fileName) {
                self.memoryCache.setObject(diskCached, forKey: cacheKey)
                DispatchQueue.main.async {
                    completion(diskCached)
                }
                return
            }

            let icon = NSWorkspace.shared.icon(forFile: app.url.path)
            let resized = self.resizeImage(icon, to: size)

            self.memoryCache.setObject(resized, forKey: cacheKey)

            self.saveToDiskCache(resized, bundleIdentifier: app.bundleIdentifier, size: size)

            DispatchQueue.main.async {
                completion(resized)
            }
        }
    }

    func preloadIcons(for apps: [AppInfo], size: NSSize = NSSize(width: 64, height: 64)) {
        cacheQueue.async { [weak self] in
            for app in apps {
                _ = self?.getIcon(for: app, size: size)
            }
        }
    }

    func clearCache() {
        memoryCache.removeAllObjects()

        try? FileManager.default.removeItem(at: diskCacheURL)
        try? FileManager.default.createDirectory(at: diskCacheURL, withIntermediateDirectories: true)
    }

    func getCacheSize() -> Int {
        return memoryCache.totalCostLimit
    }

    private func resizeImage(_ image: NSImage, to size: NSSize) -> NSImage {
        let resized = NSImage(size: size)
        resized.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size),
                   from: NSRect(origin: .zero, size: image.size),
                   operation: .copy,
                   fraction: 1.0)
        resized.unlockFocus()
        return resized
    }

    private func loadFromDiskCache(fileName: String) -> NSImage? {
        let fileURL = diskCacheURL.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return NSImage(data: data)
    }

    private func saveToDiskCache(_ image: NSImage, bundleIdentifier: String, size: NSSize) {
        cacheQueue.async { [weak self] in
            guard let self = self else { return }

            let fileName = "\(bundleIdentifier)_\(Int(size.width))x\(Int(size.height)).png"
            let fileURL = self.diskCacheURL.appendingPathComponent(fileName)

            if let tiffData = image.tiffRepresentation,
               let bitmap = NSBitmapImageRep(data: tiffData),
               let pngData = bitmap.representation(using: .png, properties: [:]) {
                do {
                    try pngData.write(to: fileURL)

                    _ = self.dbManager.saveIconCache(
                        bundleIdentifier: bundleIdentifier,
                        size: CGSize(width: size.width, height: size.height),
                        fileName: fileName
                    )
                } catch {
                    Logger.shared.logError("Failed to save icon cache: \(error.localizedDescription)")
                }
            }
        }
    }
}
