import AppKit

/// Pieces of Bip's menu that a plain menu item can't show: a header with his face, a row of round
/// action buttons, and segmented choices that apply at once while the menu stays open.
/// The same menu opens on a right-click on Bip and from the menu bar. Nothing here runs while it is closed.
enum MenuKit {
    static let width: CGFloat = 320
    static let inset: CGFloat = 14

    static func item(_ view: NSView) -> NSMenuItem {
        let i = NSMenuItem()
        i.view = view
        return i
    }

    /// A small grey title above a group of items.
    static func header(_ title: String) -> NSMenuItem {
        if #available(macOS 14.0, *) { return .sectionHeader(title: title) }
        let i = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        i.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor])
        i.isEnabled = false
        return i
    }

    static func symbol(_ name: String, color: NSColor? = nil) -> NSImage? {
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        guard let color else { return img }
        return img.withSymbolConfiguration(.init(paletteColors: [color])) ?? img
    }

    /// A colored dot, the size of a menu item's icon.
    static func dot(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 4, y: 4, width: 8, height: 8)).fill()
            return true
        }
    }

    /// Bip's face on his dark tile, like the app icon.
    static let face: NSImage = NSImage(size: NSSize(width: 32, height: 32), flipped: true) { _ in
        NSColor(srgbRed: 0.17, green: 0.16, blue: 0.15, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 32, height: 32), xRadius: 8, yRadius: 8).fill()
        Sprite.draw(Pose(), at: CGPoint(x: 2, y: 7.5), unit: 2)
        return true
    }
}

/// "Bip" and what Claude is up to, at the top of the menu.
final class MenuHeaderView: NSView {
    /// `hint`: what to look at, under the pointer.
    init(status: String, color: NSColor, hint: String? = nil) {
        super.init(frame: NSRect(x: 0, y: 0, width: MenuKit.width, height: 52))
        autoresizingMask = [.width]
        toolTip = hint
        let x = MenuKit.inset
        let face = NSImageView(image: MenuKit.face)
        face.frame = NSRect(x: x, y: 10, width: 32, height: 32)
        addSubview(face)

        let name = NSTextField(labelWithString: Variant.tagged ? Variant.label : "\(Variant.name) \(Updates.current)")   // « Botsitter Debug · branche commit », « Botsitter 2.31 »
        name.font = .systemFont(ofSize: 13, weight: .semibold)
        name.lineBreakMode = .byTruncatingMiddle
        name.frame = NSRect(x: x + 42, y: 26, width: bounds.width - x - 42 - MenuKit.inset, height: 17)
        name.autoresizingMask = [.width]
        addSubview(name)

        let dot = NSImageView(image: MenuKit.dot(color))
        dot.frame = NSRect(x: x + 38, y: 9, width: 16, height: 16)
        addSubview(dot)
        let line = NSTextField(labelWithString: status)
        line.font = .systemFont(ofSize: 11)
        line.textColor = .secondaryLabelColor
        line.lineBreakMode = .byTruncatingTail
        line.frame = NSRect(x: x + 54, y: 10, width: bounds.width - x - 54 - MenuKit.inset, height: 14)
        line.autoresizingMask = [.width]
        addSubview(line)

        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("\(Variant.name), \(status)")
        setAccessibilityHelp(hint)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
}

/// The dot on Bip's menu bar icon: something is waiting for you in his menu. Laid over the whole button, it finds
/// the icon (a "debug" title can follow it) when drawn; clicks go through to the button.
final class StatusBadge: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let button = superview as? NSButton, let cell = button.cell as? NSButtonCell else { return }
        let icon = cell.imageRect(forBounds: button.bounds)
        NSColor.systemOrange.setFill()
        NSBezierPath(ovalIn: NSRect(x: icon.maxX - 5, y: icon.minY, width: 6, height: 6)).fill()
    }
}

/// A row of round buttons with a word under each: what you can ask Bip to do right away.
final class ActionRowView: NSView {
    struct Action {
        let title: String
        let symbol: String
        let run: () -> Void
    }

    init(_ actions: [Action]) {
        super.init(frame: NSRect(x: 0, y: 0, width: MenuKit.width, height: 64))
        autoresizingMask = [.width]
        let tiles = actions.map { ActionTile($0) }
        tiles.forEach(addSubview)
        layoutTiles(tiles)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        layoutTiles(subviews.compactMap { $0 as? ActionTile })
    }

    private func layoutTiles(_ tiles: [ActionTile]) {
        guard !tiles.isEmpty else { return }
        let w = (bounds.width - 2 * (MenuKit.inset - 4)) / CGFloat(tiles.count)
        for (i, t) in tiles.enumerated() {
            t.frame = NSRect(x: MenuKit.inset - 4 + CGFloat(i) * w, y: 2, width: w, height: bounds.height - 4)
        }
    }
}

final class ActionTile: NSView {
    private let action: ActionRowView.Action
    private let icon = NSImageView()
    private let label: NSTextField
    private var hover = false { didSet { if hover != oldValue { refresh() } } }
    private var pressed = false { didSet { if pressed != oldValue { refresh() } } }
    private static let circle: CGFloat = 36

    init(_ a: ActionRowView.Action) {
        action = a
        label = NSTextField(labelWithString: a.title)
        super.init(frame: .zero)
        icon.image = NSImage(systemSymbolName: a.symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 15, weight: .medium)
        icon.imageScaling = .scaleNone
        addSubview(icon)
        label.font = .systemFont(ofSize: 10.5)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(a.title)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private var circleRect: NSRect {
        NSRect(x: (bounds.width - Self.circle) / 2, y: bounds.height - Self.circle - 2, width: Self.circle, height: Self.circle)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        icon.frame = circleRect
        label.frame = NSRect(x: -4, y: 0, width: bounds.width + 8, height: 14)   // a long word may use the gap
    }

    override func draw(_ dirtyRect: NSRect) {
        let fill: NSColor = pressed ? NSColor.controlAccentColor.blended(withFraction: 0.25, of: .black) ?? .controlAccentColor
            : hover ? .controlAccentColor : NSColor.labelColor.withAlphaComponent(0.08)
        fill.setFill()
        NSBezierPath(ovalIn: circleRect).fill()
    }

    private func refresh() {
        icon.contentTintColor = hover || pressed ? .white : .labelColor
        label.textColor = hover ? .labelColor : .secondaryLabelColor
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false; pressed = false }
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        pressed = false
        if inside { perform() }
    }
    override func accessibilityPerformPress() -> Bool { perform(); return true }

    /// Close the menu first, then act: Bip moves once you can see him.
    private func perform() {
        enclosingMenuItem?.menu?.cancelTracking()
        let run = action.run
        DispatchQueue.main.async(execute: run)
    }
}

/// A label and a segmented control: picking a segment applies at once and leaves the menu open,
/// so you see Bip change behind it.
final class SegmentRowView: NSView {
    private let onChange: (Int) -> Void
    private let title: NSTextField, control: NSSegmentedControl

    init(label: String, options: [String], selected: Int, onChange: @escaping (Int) -> Void) {
        self.onChange = onChange
        title = NSTextField(labelWithString: label)
        control = NSSegmentedControl(labels: options, trackingMode: .selectOne, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: MenuKit.width, height: 30))
        autoresizingMask = [.width]
        let x = MenuKit.inset, labelW: CGFloat = 80
        title.font = .menuFont(ofSize: 0)
        title.lineBreakMode = .byTruncatingTail
        title.frame = NSRect(x: x, y: 7, width: labelW, height: 17)
        addSubview(title)

        control.controlSize = .small
        control.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        control.segmentDistribution = .fillEqually
        control.selectedSegment = selected
        control.target = self
        control.action = #selector(changed(_:))
        control.setAccessibilityLabel(label)
        let h = control.fittingSize.height
        control.frame = NSRect(x: x + labelW, y: (bounds.height - h) / 2, width: bounds.width - x - labelW - MenuKit.inset, height: h)
        control.autoresizingMask = [.width]
        addSubview(control)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func changed(_ sender: NSSegmentedControl) { onChange(sender.selectedSegment) }

    /// Shows another choice, without it being picked; not `enabled`, nothing can be, and `hint` says why.
    func select(_ i: Int, enabled: Bool, hint: String?) {
        control.selectedSegment = i
        control.isEnabled = enabled
        title.textColor = enabled ? .labelColor : .disabledControlTextColor
        toolTip = hint
    }
}
