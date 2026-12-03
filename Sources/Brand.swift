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
}
