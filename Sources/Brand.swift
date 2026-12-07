import Cocoa

/// AI Duo's own icons (two heads side by side), drawn by the design brief in docs/.
/// Template images: macOS tints them for light and dark menu bars and the Touch Bar.
enum Brand {
    private static var cache: [String: NSImage] = [:]

    /// `name` is the file name without "@2x.png"; `points` is the logical size.
    static func icon(_ name: String, points: CGFloat) -> NSImage {
        if let hit = cache[name] { return hit }
        let image = NSImage(size: NSSize(width: points, height: points))
        for file in ["\(name).png", "\(name)@2x.png"] {
            guard let url = Paths.resource("brand/\(file)"), let data = try? Data(contentsOf: url),
                  let rep = NSBitmapImageRep(data: data) else { continue }
            rep.size = NSSize(width: points, height: points)        // @2x is the same 18 pt, just sharper
            image.addRepresentation(rep)
        }
        image.isTemplate = true
        image.accessibilityDescription = "AI Duo"
        cache[name] = image
        return image
    }

    /// Menu bar: the pair, with a small dot when someone needs you.
    static func menuBar(alert: Bool = false) -> NSImage { icon(alert ? "menubar-icon-alert" : "menubar-icon", points: 18) }

    /// Touch Bar Control Strip button.
    static func controlStrip(alert: Bool = false) -> NSImage { icon(alert ? "controlstrip-icon-alert" : "controlstrip-icon", points: 20) }

    private static var badged: [ObjectIdentifier: NSImage] = [:]

    /// The menu bar picture with a small blue arrow on its right: a new version of AI Duo is ready.
    static func withUpdateBadge(_ base: NSImage) -> NSImage {
        if base.isTemplate, let hit = badged[ObjectIdentifier(base)] { return hit }
        let side: CGFloat = 10, gap: CGFloat = 3
        let arrow = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: side, weight: .semibold))
        let size = NSSize(width: base.size.width + gap + side, height: max(base.size.height, side))
        let image = NSImage(size: size, flipped: false) { r in
            let spot = NSRect(x: 0, y: (r.height - base.size.height) / 2, width: base.size.width, height: base.size.height)
            // The icon is drawn in the menu bar's own text colour (light or dark), as macOS would.
            (base.isTemplate ? painted(base, .labelColor) : base).draw(in: spot)
            if let a = arrow {
                let s = a.size
                painted(a, .systemBlue).draw(in: NSRect(x: r.width - s.width, y: (r.height - s.height) / 2, width: s.width, height: s.height))
            }
            return true
        }
        image.accessibilityDescription = tr("AI Duo: є оновлення", "AI Duo: an update is ready")
        if base.isTemplate { badged[ObjectIdentifier(base)] = image }
        return image
    }

    /// A one-colour picture painted in `color`, drawn off-screen so nothing around it is touched.
    private static func painted(_ img: NSImage, _ color: NSColor) -> NSImage {
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(img.size.width * scale)),
                                         pixelsHigh: Int(ceil(img.size.height * scale)), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return img }
        rep.size = img.size
        let fill = color.usingColorSpace(.deviceRGB) ?? color       // taken now, in the menu bar's light or dark look
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let r = NSRect(origin: .zero, size: img.size)
        img.draw(in: r)
        fill.set()
        r.fill(using: .sourceAtop)
        NSGraphicsContext.restoreGraphicsState()
        let out = NSImage(size: img.size)
        out.addRepresentation(rep)
        return out
    }
}
