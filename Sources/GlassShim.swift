import AppKit

// Older SDKs (before macOS 26, Swift < 6.2) have no NSGlassEffectView. This stand-in only lets the code
// compile: every use is behind `if #available(macOS 26.0, *)`, so it never runs on those systems.
#if !compiler(>=6.2)
class NSGlassEffectView: NSView {
    var contentView: NSView?
    var cornerRadius: CGFloat = 0
    var tintColor: NSColor?
}
#endif
