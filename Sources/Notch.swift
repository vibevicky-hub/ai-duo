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
    /// Where AI Duo's own menu bar icon is, so the pets keep off it too.
    var ownIcon: (() -> NSRect?)?
    private var panel: NSPanel?
    private var timer: Timer?
    private let room = MenuBarRoom()
    private var roomCheckedAt = Date.distantPast
    private var measuredOnce = false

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
        let h = g.height + view.tabHeight + 2 * view.lineHeight + 24
        panel.setFrame(NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h), display: true)
    }

    private func tick() {
        guard let panel else { return }
        if Date().timeIntervalSince(roomCheckedAt) > 1.5 { roomCheckedAt = Date(); checkRoom() }
        // Hovering the island shows its text. Clicks are taken only on the strip with the pets;
        // the text that drops down below it never blocks what's under it.
        let tab = panel.convertToScreen(view.convert(view.islandRect, to: nil)).insetBy(dx: -2, dy: -2)
        let drop = panel.convertToScreen(view.convert(view.dropRect, to: nil))
        let mouse = NSEvent.mouseLocation
        view.hovering = tab.contains(mouse) || (drop.height > 1 && drop.insetBy(dx: -2, dy: -2).contains(mouse))
        panel.ignoresMouseEvents = !tab.contains(mouse)
        view.step()
    }

    /// Measures the free menu bar beside the notch (in the background) and hands it to the view.
    private func checkRoom() {
        guard let screen = NSScreen.screens.first else { return }
        let g = NotchGeometry(screen: screen)
        let notchLeft = screen.frame.midX - g.width / 2, notchRight = screen.frame.midX + g.width / 2
        let icon = ownIcon?()
        room.measure(notchLeft: notchLeft, notchRight: notchRight, barHeight: g.height, screenWidth: screen.frame.width) { [weak self] free in
            guard let self else { return }
            var free = free
            // Our own menu bar icon is something to keep clear of as well.
            if var f = free, let icon, icon.width > 0 {
                if icon.maxX <= notchLeft + 2 { f.left = min(f.left, notchLeft - icon.maxX) }
                else if icon.minX >= notchRight - 2 { f.right = min(f.right, icon.minX - notchRight) }
                free = f
            }
            let wasBeside = self.view.beside, first = !self.measuredOnce
            self.measuredOnce = true
            self.view.room = free
            self.view.step()
            let room = free.map { "free menu bar beside the notch: \(Int($0.left)) pt left, \(Int($0.right)) pt right" }
                ?? "free menu bar beside the notch: unknown (no Accessibility)"
            if self.view.beside != wasBeside {
                Timeline.note((self.view.beside ? "the pets went back beside the notch"
                                                : "menus or icons reach the notch: the pets moved under it for now") + " (\(room))")
            } else if first {
                Timeline.note("pets \(self.view.beside ? "beside" : "under") the notch (\(room))")
            }
        }
    }
}

/// The black island, like the iPhone's Dynamic Island: small pets on both sides of the notch
/// (Claude on the left, ChatGPT on the right), and a panel with a phrase drops down below it when
/// you hover it (what the two are doing, or the phrase of the day) or hold a pet (details). The
/// pets go beside the notch only where the menu bar is free: when menus or icons reach the notch,
/// they sit in a little tab under it instead, so nothing is ever covered.
final class NotchView: NSView {
    var notchWidth: CGFloat = 180
    var notchHeight: CGFloat = 24
    let lineHeight: CGFloat = 30
    private let petSize: CGFloat = 22
    /// The tab's height: a pet and a little air around it.
    let tabHeight: CGFloat = 28
    /// Pets beside the notch are smaller: 15 points is exactly half of the 60-pixel drawings.
    private let sidePet: CGFloat = 15
    private var sideWing: CGFloat {
        max(PetPainter.width(.claude, height: sidePet, compact: true),
            PetPainter.width(.chatgpt, height: sidePet, compact: true)) + 10
    }
    /// Free menu bar on each side of the notch (nil: unknown, the pets go beside it anyway).
    var room: (left: CGFloat, right: CGFloat)?
    /// Beside the notch, or (when the menu bar is full up to it) in the tab under it.
    private(set) var beside = true
    private var curLeft: CGFloat = 0
    private var curRight: CGFloat = 0
    /// Room for one pet: enough for Claude's little scene.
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

    /// Narrower than the notch, so it hangs from the flat part of the notch's lower edge.
    private var tabWidth: CGFloat { min(notchWidth - 24, 2 * wing + 10) }

    /// Where the pets are: the notch with a wing on each side that has a pet, or the tab under it.
    var islandRect: NSRect {
        if beside {
            return NSRect(x: bounds.width / 2 - notchWidth / 2 - curLeft, y: 0,
                          width: notchWidth + curLeft + curRight, height: notchHeight)
        }
        return NSRect(x: (bounds.width - tabWidth) / 2, y: notchHeight, width: tabWidth, height: tabHeight)
    }

    /// The panel that unfolds below the island (no height while it is closed).
    var dropRect: NSRect {
        let top = islandRect.maxY
        return NSRect(x: (bounds.width - curW) / 2, y: top, width: curW, height: max(0, curH - top))
    }

    /// Picks beside or under from the free room (with a little slack, so it doesn't flicker) and
    /// eases each wing toward its width: a wing only for a pet whose AI is open.
    private func layOut() {
        let needL: CGFloat = claude.mood != .off ? sideWing : 0
        let needR: CGFloat = chatgpt.mood != .off ? sideWing : 0
        if let r = room {
            let gap: CGFloat = 6
            if beside && (r.left < needL + gap || r.right < needR + gap) { beside = false }
            else if !beside && r.left >= needL + gap + 6 && r.right >= needR + gap + 6 { beside = true }
        } else {
            beside = true
        }
        curLeft += (needL - curLeft) * 0.25
        curRight += (needR - curRight) * 0.25
        if abs(needL - curLeft) < 0.5 { curLeft = needL }
        if abs(needR - curRight) < 0.5 { curRight = needR }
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

    /// Called 60 times a second: eases the panel under the island toward its target size. It opens
    /// at its full width and only its height moves, so it unfolds downward instead of zooming.
    func step() {
        if let d = details, d.until < Date() { details = nil }
        layOut()
        let ls = lines
        let island = islandRect
        let base = island.maxY
        let closed = curH <= base + 0.5
        var th = base
        if !ls.isEmpty {
            let textW = ls.map(\.width).max() ?? 0
            let tw = min(bounds.width - 8, max(island.width, textW + 48))
            th = base + 4 + CGFloat(ls.count) * lineHeight + 6
            if closed { curW = tw } else { curW += (tw - curW) * 0.22 }
            if abs(tw - curW) < 0.5 { curW = tw }
        } else if closed {
            curW = island.width
        }
        if curH == 0 { curH = th }
        curH += (th - curH) * 0.22
        if abs(th - curH) < 0.5 { curH = th }
        needsDisplay = true
    }

    /// A box with its own roundness for the top and the bottom corners.
    private func box(_ r: NSRect, top: CGFloat, bottom: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: r.minX + top, y: r.minY))
        path.line(to: NSPoint(x: r.maxX - top, y: r.minY))
        if top > 0 { path.appendArc(withCenter: NSPoint(x: r.maxX - top, y: r.minY + top), radius: top, startAngle: 270, endAngle: 360) }
        path.line(to: NSPoint(x: r.maxX, y: r.maxY - bottom))
        if bottom > 0 { path.appendArc(withCenter: NSPoint(x: r.maxX - bottom, y: r.maxY - bottom), radius: bottom, startAngle: 0, endAngle: 90) }
        path.line(to: NSPoint(x: r.minX + bottom, y: r.maxY))
        if bottom > 0 { path.appendArc(withCenter: NSPoint(x: r.minX + bottom, y: r.maxY - bottom), radius: bottom, startAngle: 90, endAngle: 180) }
        path.line(to: NSPoint(x: r.minX, y: r.minY + top))
        if top > 0 { path.appendArc(withCenter: NSPoint(x: r.minX + top, y: r.minY + top), radius: top, startAngle: 180, endAngle: 270) }
        path.close()
        return path
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = islandRect, drop = dropRect
        guard r.width > 1 else { return }
        NSGraphicsContext.current?.imageInterpolation = .none

        // Closed: the island with rounded bottom corners. Open: the island, and under it the panel,
        // which may be wider. The tab under the notch starts a few points up, behind the notch, so
        // no light shows between.
        let tab = beside ? r : NSRect(x: r.minX, y: r.minY - 6, width: r.width, height: r.height + 6)
        let path: NSBezierPath
        if drop.height > 0.5 {
            path = box(NSRect(x: tab.minX, y: tab.minY, width: tab.width, height: tab.height + 1), top: 0, bottom: 0)
            let round = min(12, drop.height / 2)
            path.append(box(drop, top: min(round, max(0, (drop.width - r.width) / 2)), bottom: round))
        } else {
            path = box(tab, top: 0, bottom: 10)
        }
        NSColor.black.setFill()
        path.fill()

        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        hits = []

        if beside {
            // Each pet in its own wing beside the notch, smaller than in the tab.
            let ps = sidePet, y = r.minY + (r.height - ps) / 2
            let cw = PetPainter.width(.claude, height: ps, compact: true)
            let gw = PetPainter.width(.chatgpt, height: ps, compact: true)
            if claude.mood != .off && curLeft > 1 {
                PetPainter.draw(.claude, mood: claude.mood, in: NSRect(x: r.minX + (curLeft - cw) / 2 + 1, y: y, width: cw, height: ps), compact: true)
                hits.append((NSRect(x: r.minX, y: r.minY, width: curLeft, height: r.height), .claude))
            }
            if chatgpt.mood != .off && curRight > 1 {
                PetPainter.draw(.chatgpt, mood: chatgpt.mood, in: NSRect(x: r.maxX - curRight + (curRight - gw) / 2 - 1, y: y, width: gw, height: ps), compact: true)
                hits.append((NSRect(x: r.maxX - curRight, y: r.minY, width: curRight, height: r.height), .chatgpt))
            }
        } else {
            // The two pets side by side in the tab, each in its own half.
            let ps = petSize, half = r.width / 2
            let wy = r.minY + (tabHeight - ps) / 2 - 1
            let cw = PetPainter.width(.claude, height: ps, compact: true)
            let left = NSRect(x: r.minX + (half - cw) / 2 + 1, y: wy, width: cw, height: ps)
            let gw = PetPainter.width(.chatgpt, height: ps, compact: true)
            let right = NSRect(x: r.midX + (half - gw) / 2 - 1, y: wy, width: gw, height: ps)
            // A pet whose AI isn't open stays out of sight.
            if claude.mood != .off {
                PetPainter.draw(.claude, mood: claude.mood, in: left, compact: true)
                hits.append((NSRect(x: r.minX, y: r.minY, width: half, height: tabHeight), .claude))
            }
            if chatgpt.mood != .off {
                PetPainter.draw(.chatgpt, mood: chatgpt.mood, in: right, compact: true)
                hits.append((NSRect(x: r.midX, y: r.minY, width: half, height: tabHeight), .chatgpt))
            }
        }

        // Lines that drop down under the island.
        var y = drop.minY + 4
        for line in lines {
            // Each line (icon + text) is centred in the panel.
            var x = max(drop.minX + 14, drop.midX - line.width / 2)
            if let pet = line.pet {
                let iw = PetPainter.width(pet, height: 22, compact: true)
                PetPainter.draw(pet, mood: status(pet).mood, in: NSRect(x: x, y: y + (lineHeight - 22) / 2, width: iw, height: 22), compact: true)
                x += line.iconWidth
            }
            StatusText.draw(title: line.text, dots: line.dots, sub: line.sub, color: line.color,
                            x: x, midY: y + lineHeight / 2, maxWidth: max(0, drop.maxX - 14 - x))
            hits.append((NSRect(x: drop.minX, y: y, width: drop.width, height: lineHeight), line.pet))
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
