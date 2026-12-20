import AppKit
import ScreenCaptureKit

/// How much of the menu bar is free on either side of the notch, for him to cover nothing there.
///
/// At its right, the icons: macOS tells where each of them is, without any permission. At its left, the menus of the app
/// in front: they are only words drawn in the bar, so they take a picture of it (the bar alone, one pixel per point), as
/// he already takes of what is under him in his corner. Without that permission, nobody knows about the left.
enum MenuBarRoom {
    /// From the notch's edge to the first thing there, in points. `left`: nil if it is not known, or was not needed.
    struct Free: Equatable { var right: CGFloat, left: CGFloat? }

    private static let queue = DispatchQueue(label: "bip.menubar", qos: .utility)
    /// An icon's window is wider than its drawing: that much of it, on each side, shows nothing.
    private static let padding: CGFloat = 6
    /// Between two neighbours, what makes it a letter or an icon rather than the bar's own shades (out of 255).
    private static let step = 24

    /// Looks beside the notch of `screen`, away from the main thread, and answers on it. At its left only if there is less
    /// than `need` at its right. Nil: no menu bar to be seen (an app in full screen), or a look that failed.
    static func look(_ screen: NSScreen, _ notch: NSRect, need: CGFloat, _ done: @escaping (Free?) -> Void) {
        let top = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY, me = Int(getpid())
        let bar = CGRect(x: screen.frame.minX, y: top - screen.frame.maxY, width: screen.frame.width, height: notch.height)     // y down
        func answer(_ f: Free?) { DispatchQueue.main.async { done(f) } }
        queue.async {
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            var window: CGWindowID?, icons: [CGRect] = []
            for w in list where (w[kCGWindowOwnerPID as String] as? Int) != me {
                guard let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d),
                      r.height < 80, abs(r.minY - bar.minY) < 4, r.maxX > bar.minX, r.minX < bar.maxX else { continue }
                switch w[kCGWindowLayer as String] as? Int {
                case Int(CGWindowLevelForKey(.mainMenuWindow)): if r.width > bar.width - 2 { window = w[kCGWindowNumber as String] as? CGWindowID }
                case Int(CGWindowLevelForKey(.statusWindow)): icons.append(r)
                default: break
                }
            }
            // The clock is always there: without a single icon, the bar is hidden.
            guard let window, !icons.isEmpty else { answer(nil); return }
            let first = icons.filter { $0.midX > notch.midX }.map(\.minX).min() ?? bar.maxX
            let right = max(0, first - notch.maxX + padding)
            guard right < need, ContentWatch.supported, ContentWatch.allowed, #available(macOS 14.0, *) else {
                answer(Free(right: right, left: nil))
                return
            }
            picture(of: window, bar.size) { img in
                answer(Free(right: right, left: img.map { notch.minX - bar.minX - end(of: $0, before: notch.minX - bar.minX) - padding }))
            }
        }
    }

    @available(macOS 14.0, *)
    private static func picture(of window: CGWindowID, _ size: CGSize, _ done: @escaping (CGImage?) -> Void) {
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, _ in
            guard let w = content?.windows.first(where: { $0.windowID == window }) else { done(nil); return }
            let config = SCStreamConfiguration()
            config.width = Int(size.width)
            config.height = Int(size.height)
            config.showsCursor = false
            config.pixelFormat = kCVPixelFormatType_32BGRA
            SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: config) { img, _ in done(img) }
        }
    }

    /// Where the last thing drawn before `limit` ends. The bar itself is see-through, its words dark or light: a change of
    /// any color, or of how much shows through, counts.
    static func end(of img: CGImage, before limit: CGFloat) -> CGFloat {
        let w = img.width, h = img.height, last = min(w - 1, Int(limit) - 1)
        guard w > 2, h > 8, last > 1,
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let p = c.data?.assumingMemoryBound(to: UInt8.self) else { return 0 }
        for x in stride(from: last - 1, through: 0, by: -1) {
            for y in 3..<(h - 3) {
                let i = (y * w + x) * 4
                for k in 0..<4 where abs(Int(p[i + k]) - Int(p[i + 4 + k])) >= step { return CGFloat(x + 1) }
            }
        }
        return 0
    }
}
