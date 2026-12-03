import Cocoa

/// Size of the camera notch, or of a simulated one on Macs without it.
struct NotchGeometry {
    let width: CGFloat
    let height: CGFloat
    let real: Bool

    init(screen: NSScreen) {
        if #available(macOS 12.0, *), screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            width = screen.frame.width - left.width - right.width
            height = screen.safeAreaInsets.top
            real = true
        } else {
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            height = menuBar > 10 ? menuBar : 24
            width = 180
            real = false
        }
    }

    static var mainScreenHasNotch: Bool {
        guard let screen = NSScreen.screens.first else { return false }
        return NotchGeometry(screen: screen).real
    }
}

/// A borderless panel glued to the top of the screen that hosts the island around the notch.
final class NotchController {
    let view = NotchView()
    private var panel: NSPanel?
    private var timer: Timer?

    func start() {
        guard panel == nil else { return }
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.isMovable = false
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.contentView = view
        panel = p
        place()
        p.orderFrontRegardless()
        NotificationCenter.default.addObserver(self, selector: #selector(place),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Out of the way (e.g. during a full-screen video) without tearing everything down.
    func setHidden(_ hidden: Bool) {
        guard let panel else { return }
        if hidden { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func place() {
        guard let panel, let screen = NSScreen.screens.first else { return }
        let g = NotchGeometry(screen: screen)
        view.notchWidth = g.width
        view.notchHeight = g.height
        let w: CGFloat = 560
        let h = g.height + 2 * view.lineHeight + 24
        panel.setFrame(NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h), display: true)
    }

    private func tick() {
        guard let panel else { return }
        // Hovering the island shows its text. Clicks are taken only on the strip beside the notch
        // (where the pets are); the text that drops down below never blocks what's under it.
        let island = panel.convertToScreen(view.convert(view.islandRect, to: nil))
        let mouse = NSEvent.mouseLocation
        let inside = island.insetBy(dx: -2, dy: -2).contains(mouse)
        let strip = NSRect(x: island.minX, y: island.maxY - view.notchHeight, width: island.width, height: view.notchHeight)
        view.hovering = inside
        panel.ignoresMouseEvents = !strip.insetBy(dx: -2, dy: -2).contains(mouse)
        view.step()
    }
}

/// The black island: pets sit on both sides of the notch, and it drops down with a phrase
/// when someone needs you, when you hover it (meme of the day) or when you hold a pet (details).
final class NotchView: NSView {
    var notchWidth: CGFloat = 180
    var notchHeight: CGFloat = 24
    let lineHeight: CGFloat = 30
    private var petSize: CGFloat { min(22, notchHeight - 2) }
    /// Room on each side of the notch: enough for Claude's little scene.
    private var wing: CGFloat {
        max(36, max(PetPainter.width(.claude, height: petSize, compact: true),
                    PetPainter.width(.chatgpt, height: petSize, compact: true)) + 8)
    }

    var claude = PetStatus()
    var chatgpt = PetStatus()
    var hovering = false { didSet { if hovering && !oldValue { hoverMeme = Jokes.current() } } }
    var onTap: ((Pet) -> Void)?

    private var details: (pet: Pet, until: Date)?
    private var hoverMeme = ""
    private var curW: CGFloat = 0
    private var curH: CGFloat = 0
    private var hits: [(NSRect, Pet?)] = []
    private let start = Date()
    private let font = NSFont.systemFont(ofSize: 13, weight: .medium)

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var islandRect: NSRect {
        NSRect(x: (bounds.width - curW) / 2, y: 0, width: curW, height: curH)
    }

    private func status(_ pet: Pet) -> PetStatus { pet == .claude ? claude : chatgpt }

    private struct Line {
        let pet: Pet?
        let text: String
        var dots = -1
        var sub = ""
        let color: NSColor
        /// Pet icon + gap + text, so the whole line can be centred.
        var width: CGFloat { iconWidth + StatusText.width(title: text, dots: dots, sub: sub) }
        var iconWidth: CGFloat { pet.map { PetPainter.width($0, height: 22, compact: true) + 8 } ?? 0 }
    }

    private var lines: [Line] {
        if let d = details, d.until > Date() {
            let s = status(d.pet)
            return [Line(pet: d.pet, text: s.detail.isEmpty ? tr("Поки нічого цікавого", "Nothing interesting yet") : s.detail, color: .white)]
        }
        // Without the mouse on it the island stays small: only the pets' animations, no text.
        guard hovering else { return [] }
        var out: [Line] = []
        for pet in [Pet.claude, .chatgpt] {
            let s = status(pet)
            if s.mood > .idle {
                let text = s.count > 1 && s.mood != .working ? "\(s.text) (\(s.count))" : s.text
                out.append(Line(pet: pet, text: text, dots: s.dots, sub: s.sub, color: Palette.color(for: s.mood)))
            }
        }
        if out.isEmpty && hovering {
            out.append(Line(pet: nil, text: hoverMeme, color: NSColor(white: 0.8, alpha: 1)))
        }
        return out
    }

    /// Called 60 times a second: eases the island toward its target size.
    func step() {
        if let d = details, d.until < Date() { details = nil }
        let ls = lines
        let baseW = notchWidth + 2 * wing
        var tw = baseW, th = notchHeight
        if !ls.isEmpty {
            let textW = ls.map(\.width).max() ?? 0
            tw = min(bounds.width - 8, max(baseW + 40, textW + 48))
            th = notchHeight + 6 + CGFloat(ls.count) * lineHeight + 6
        }
        if curW == 0 { curW = tw; curH = th }
        curW += (tw - curW) * 0.22
        curH += (th - curH) * 0.22
        if abs(tw - curW) < 0.5 { curW = tw }
        if abs(th - curH) < 0.5 { curH = th }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = islandRect
        guard r.width > 1 else { return }
        NSGraphicsContext.current?.imageInterpolation = .none

        let rad = min(12, r.height / 2)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: r.minX, y: r.minY))
        path.line(to: NSPoint(x: r.maxX, y: r.minY))
        path.line(to: NSPoint(x: r.maxX, y: r.maxY - rad))
        path.appendArc(withCenter: NSPoint(x: r.maxX - rad, y: r.maxY - rad), radius: rad, startAngle: 0, endAngle: 90)
        path.line(to: NSPoint(x: r.minX + rad, y: r.maxY))
        path.appendArc(withCenter: NSPoint(x: r.minX + rad, y: r.maxY - rad), radius: rad, startAngle: 90, endAngle: 180)
        path.close()
        NSColor.black.setFill()
        path.fill()

        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        hits = []

        // Pets on both sides of the notch.
        let ps = petSize
        let wy = (notchHeight - ps) / 2
        let cw = PetPainter.width(.claude, height: ps, compact: true)
        let left = NSRect(x: r.minX + (wing - cw) / 2 + 1, y: wy, width: cw, height: ps)
        let gw = PetPainter.width(.chatgpt, height: ps, compact: true)
        let right = NSRect(x: r.maxX - wing + (wing - gw) / 2 - 1, y: wy, width: gw, height: ps)
        // A pet whose AI isn't open stays out of sight.
        if claude.mood != .off {
            PetPainter.draw(.claude, mood: claude.mood, in: left, compact: true)
            hits.append((NSRect(x: r.minX, y: 0, width: wing, height: notchHeight), .claude))
        }
        if chatgpt.mood != .off {
            PetPainter.draw(.chatgpt, mood: chatgpt.mood, in: right, compact: true)
            hits.append((NSRect(x: r.maxX - wing, y: 0, width: wing, height: notchHeight), .chatgpt))
        }

        // Lines that drop down under the notch.
        var y = notchHeight + 6
        for line in lines {
            // Each line (icon + text) is centred in the island.
            var x = max(r.minX + 14, r.midX - line.width / 2)
            if let pet = line.pet {
                let iw = PetPainter.width(pet, height: 22, compact: true)
                PetPainter.draw(pet, mood: status(pet).mood, in: NSRect(x: x, y: y + (lineHeight - 22) / 2, width: iw, height: 22), compact: true)
                x += line.iconWidth
            }
            StatusText.draw(title: line.text, dots: line.dots, sub: line.sub, color: line.color,
                            x: x, midY: y + lineHeight / 2, maxWidth: max(0, r.maxX - 14 - x))
            hits.append((NSRect(x: r.minX, y: y, width: r.width, height: lineHeight), line.pet))
            y += lineHeight
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: - Mouse: click opens, hold shows details

    private var holdTimer: Timer?
    private var holdFired = false
    private var downPet: Pet?

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        downPet = hits.last { $0.0.contains(p) }?.1
        holdFired = false
        holdTimer?.invalidate()
        if let pet = downPet, details == nil {
            holdTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
                self?.holdFired = true
                self?.details = (pet, Date().addingTimeInterval(6))
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        holdTimer?.invalidate()
        defer { downPet = nil; holdFired = false }
        if holdFired { return }
        if details != nil { details = nil; return }
        if let pet = downPet { onTap?(pet) }
    }
}

enum Palette {
    static let amber = NSColor(calibratedRed: 0.98, green: 0.78, blue: 0.20, alpha: 1)
    static let green = NSColor(calibratedRed: 0.55, green: 0.85, blue: 0.40, alpha: 1)

    static func color(for mood: Mood) -> NSColor {
        switch mood {
        case .working: return NSColor(white: 0.85, alpha: 1)
        case .done: return green
        default: return amber
        }
    }
}

enum Jokes {
    /// Meme of the day, or a fresh phrase when that mode is off.
    static func current() -> String {
        PetBarView.memeOfTheDay
            ? Texts.ofTheDay("idle", fallback: tr("Добре роби, погано не роби", "Do good, don't do bad"))
            : Texts.next("idle", fallback: tr("Добре роби, погано не роби", "Do good, don't do bad"))
    }
}
