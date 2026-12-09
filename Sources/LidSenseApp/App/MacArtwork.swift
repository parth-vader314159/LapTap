import AppKit
import ImageIO
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// The picture of *this* Mac (the same artwork macOS shows in About This Mac — right model, right colour)
/// and the user's current desktop picture, used to draw the zones on something that looks like their Mac.
///
/// Both are read locally when needed and never stored or sent anywhere. If either can't be used (a desktop
/// Mac icon, a dynamic or video wallpaper), the views fall back to a drawn MacBook and a gradient.
@MainActor @Observable
final class MacArtwork {
    static let shared = MacArtwork()

    /// The Mac's image, cropped to the machine.
    private(set) var machine: CGImage?
    /// The display area inside `machine`, in unit coordinates (origin top-left).
    private(set) var screenRect: CGRect?
    private(set) var wallpaper: CGImage?
    /// Just the lid (display and its frame), for the inclined view where the keyboard deck is drawn separately.
    private(set) var lid: CGImage?
    /// The display area inside `lid`, in unit coordinates (origin top-left).
    private(set) var lidScreenRect: CGRect?
    /// Colour of the aluminium, sampled from the artwork (used for the keyboard deck drawing).
    private(set) var bodyColor = Color(white: 0.78)
    private(set) var isNotched = true
    let modelName: String
    let modelCode: String

    /// Snapshots for the docs use a neutral picture instead of the user's wallpaper.
    @ObservationIgnored var useNeutralWallpaper = false
    @ObservationIgnored private var wallpaperURL: URL?

    private init() {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &buf, &size, nil, 0)
        modelCode = String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let type = UTType(tag: modelCode, tagClass: UTTagClass(rawValue: "com.apple.device-model-code"), conformingTo: nil)
        modelName = type?.localizedDescription ?? "MacBook"
        if let type { isNotched = type.conforms(to: UTType("com.apple.mac.notched-laptop") ?? .item) || !type.conforms(to: UTType("com.apple.mac.notchless-laptop") ?? .item) }
        loadMachine()
        refreshWallpaper()
    }

    var hasMachineImage: Bool { machine != nil && screenRect != nil }

    /// Re-reads the desktop picture if it changed (cheap when it didn't).
    func refreshWallpaper() {
        if useNeutralWallpaper { wallpaper = nil; wallpaperURL = nil; return }
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else { wallpaper = nil; return }
        guard url != wallpaperURL else { return }
        wallpaperURL = url
        wallpaper = Self.thumbnail(url, maxPixels: 1600)
    }

    private static func thumbnail(_ url: URL, maxPixels: Int) -> CGImage? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue,
              let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    // MARK: Machine artwork

    private func loadMachine() {
        guard let icon = NSImage(named: NSImage.computerName) else { return }
        let px = 1024
        guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: px * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        icon.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        guard let full = ctx.makeImage(), let data = ctx.data else { return }
        let pixels = data.bindMemory(to: UInt8.self, capacity: px * px * 4)
        // Memory row 0 is the top of the image.
        func rgba(_ x: Int, _ y: Int) -> (r: Double, g: Double, b: Double, a: Double) {
            let i = (y * px + x) * 4
            let a = Double(pixels[i + 3]) / 255
            guard a > 0 else { return (0, 0, 0, 0) }
            return (Double(pixels[i]) / 255 / a, Double(pixels[i + 1]) / 255 / a, Double(pixels[i + 2]) / 255 / a, a)
        }
        // 1. Crop to the machine.
        var minX = px, minY = px, maxX = -1, maxY = -1
        for y in stride(from: 0, to: px, by: 2) {
            for x in stride(from: 0, to: px, by: 2) where rgba(x, y).a > 0.08 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX > minX + 100, maxY > minY + 100 else { return }
        let crop = CGRect(x: minX, y: minY, width: maxX - minX + 2, height: maxY - minY + 2)
        guard let cropped = full.cropping(to: crop) else { return }
        // 2. Find the display: a bright area surrounded by the near-black bezel.
        func lum(_ x: Int, _ y: Int) -> Double { let c = rgba(x, y); return c.a < 0.5 ? 0 : 0.299 * c.r + 0.587 * c.g + 0.114 * c.b }
        let w = Int(crop.width), h = Int(crop.height)
        let sx = minX + w / 2, sy = minY + Int(Double(h) * 0.45)
        guard lum(sx, sy) > 0.3 else { return }   // not a laptop-with-a-screen picture
        func walk(_ x0: Int, _ y0: Int, dx: Int, dy: Int) -> Int {
            var x = x0, y = y0
            while x > minX, x < maxX, y > minY, y < maxY, lum(x, y) > 0.15 { x += dx; y += dy }
            return dx != 0 ? x : y
        }
        let left = walk(sx, sy, dx: -1, dy: 0), right = walk(sx, sy, dx: 1, dy: 0)
        let colX = minX + Int(Double(w) * 0.3)   // away from the notch
        let top = walk(colX, sy, dx: 0, dy: -1), bottom = walk(colX, sy, dx: 0, dy: 1)
        let rect = CGRect(x: Double(left + 1 - minX) / Double(w), y: Double(top + 1 - minY) / Double(h),
                          width: Double(right - left - 1) / Double(w), height: Double(bottom - top - 1) / Double(h))
        guard rect.width > 0.6, rect.height > 0.5, rect.maxY < 0.98 else { return }
        // 3. Aluminium colour from the front edge of the base.
        var acc = (r: 0.0, g: 0.0, b: 0.0, n: 0.0)
        for y in stride(from: maxY - h / 25, through: maxY - h / 80, by: 2) {
            for x in stride(from: minX + w / 5, to: minX + 4 * w / 5, by: 4) {
                let c = rgba(x, y)
                if c.a > 0.95 { acc.r += c.r; acc.g += c.g; acc.b += c.b; acc.n += 1 }
            }
        }
        if acc.n > 20 { bodyColor = Color(red: acc.r / acc.n, green: acc.g / acc.n, blue: acc.b / acc.n) }
        machine = cropped
        screenRect = rect
        // 4. The lid alone: from the top down to where the base starts (the first row clearly wider than the lid).
        func span(_ y: Int) -> (Int, Int)? {
            var l = -1, r = -1
            for x in stride(from: minX, through: maxX, by: 1) where rgba(x, y).a > 0.5 { if l < 0 { l = x }; r = x }
            return l < 0 ? nil : (l, r)
        }
        if let (ll, lr) = span(sy) {
            let lidW = lr - ll
            var y = bottom + 2
            while y < maxY, let (l, r) = span(y), r - l <= lidW + lidW / 30 { y += 1 }
            if y < maxY, y > bottom, let lidImg = full.cropping(to: CGRect(x: ll, y: minY, width: lidW + 1, height: y - minY)) {
                lid = lidImg
                lidScreenRect = CGRect(x: Double(left + 1 - ll) / Double(lidW + 1), y: Double(top + 1 - minY) / Double(y - minY),
                                       width: Double(right - left - 1) / Double(lidW + 1), height: Double(bottom - top - 1) / Double(y - minY))
            }
        }
    }
}
