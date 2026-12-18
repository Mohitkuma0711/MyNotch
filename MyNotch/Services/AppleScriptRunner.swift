import AppKit

/// Runs AppleScript off the main thread, one script at a time.
/// Never targets an app that isn't already running (that would launch it).
enum AppleScriptRunner {
    private static let queue = DispatchQueue(label: "app.mynotch.applescript", qos: .userInitiated)

    static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// Runs `source` and maps the result descriptor on the background queue.
    static func run<T>(_ source: String, map: @escaping (NSAppleEventDescriptor) -> T?, completion: @escaping @MainActor (T?) -> Void) {
        queue.async {
            var error: NSDictionary?
            let descriptor = NSAppleScript(source: source)?.executeAndReturnError(&error)
            let value = descriptor.flatMap(map)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { completion(value) }
            }
        }
    }

    static func runIgnoringResult(_ source: String) {
        queue.async {
            var error: NSDictionary?
            _ = NSAppleScript(source: source)?.executeAndReturnError(&error)
        }
    }
}

extension NSImage {
    /// Average color, brightened so it reads well on black.
    var vibrantAverageColor: NSColor {
        let size = NSSize(width: 8, height: 8)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return .white }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        for x in 0..<8 {
            for y in 0..<8 {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                r += c.redComponent; g += c.greenComponent; b += c.blueComponent
            }
        }
        let average = NSColor(deviceRed: r / 64, green: g / 64, blue: b / 64, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return NSColor(hue: hue, saturation: min(saturation * 1.2, 0.85), brightness: max(brightness, 0.75), alpha: 1)
    }
}
