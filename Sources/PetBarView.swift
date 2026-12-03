import Cocoa

/// The whole custom part of the Touch Bar: two pets, their phrases and the joke ticker.
final class PetBarView: NSView {
    var claude = PetStatus() { didSet { if claude != oldValue { needsDisplay = true } } }
    var chatgpt = PetStatus() { didSet { if chatgpt != oldValue { needsDisplay = true } } }

    var onTap: ((Pet) -> Void)?

    private var regions: [(Pet, ClosedRange<CGFloat>)] = []
    private var jokeRegion: ClosedRange<CGFloat>?
    private var details: (pet: Pet, until: Date)?
    private var holdTimer: Timer?
    private var heldPet: Pet?
    private var animation: Timer?
    private let start = Date()

    private var joke = ""
    private var jokeOffset: CGFloat = 0
    private var jokeShownAt = Date()

    private let font = NSFont.systemFont(ofSize: 14, weight: .medium)

    override init(frame: NSRect) {
        super.init(frame: frame)
        allowedTouchTypes = [.direct]
        wantsRestingTouches = false
        nextJoke()
        animation = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            self?.step()
        }
        RunLoop.main.add(animation!, forMode: .common)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 700, height: 30) }

    private var time: TimeInterval { Date().timeIntervalSince(start) }

    private func step() {
        if let d = details, d.until < Date() { details = nil }
        jokeOffset += 1.2
        needsDisplay = true
    }

    // MARK: - Drawing

    override var isFlipped: Bool { true }

    /// Layout: Claude on the left, ChatGPT on the right, each with its own text right next to it.
    /// The meme of the day sits in the middle only while neither of them is doing anything.
    /// A pet whose AI isn't open is left out entirely.
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.imageInterpolation = .none
        jokeRegion = nil
        regions = []
        let w = bounds.width, h = bounds.height
        let showC = claude.mood != .off, showG = chatgpt.mood != .off
        let cw = PetPainter.width(.claude, height: h, compact: false)
        // ChatGPT: its drawing's width, plus room for the "?" and confetti on square drawings.
        let gw = max(46, PetPainter.width(.chatgpt, height: h, compact: false) + 2)
        if showC {
            PetPainter.draw(.claude, mood: claude.mood, in: NSRect(x: 2, y: 0, width: cw, height: h), compact: false)
            regions.append((.claude, 0...(cw + 4)))
        }
        if showG {
            PetPainter.draw(.chatgpt, mood: chatgpt.mood, in: NSRect(x: w - gw - 2, y: 0, width: gw, height: h), compact: false)
            regions.append((.chatgpt, (w - gw - 4)...w))
        }
        let left = showC ? cw + 10 : 8, right = showG ? w - gw - 10 : w - 8
        let area = NSRect(x: left, y: 0, width: max(0, right - left), height: h)

        if let d = details {
            let s = d.pet == .claude ? claude : chatgpt
            drawCentered(title: s.detail.isEmpty ? tr("Поки нічого цікавого", "Nothing interesting yet") : s.detail, dots: -1, sub: "", color: .white, in: area)
            regions.append((d.pet, area.minX...area.maxX))
            return
        }
        let cTalks = showC && claude.mood > .idle, gTalks = showG && chatgpt.mood > .idle
        if !cTalks && !gTalks {
            jokeRegion = area.minX...area.maxX          // nobody has news: the meme of the day
            drawJoke(in: area)
            return
        }
        // Each one talks on its own side; when both do, they share the space half and half.
        let gap: CGFloat = 16
        let cSpace = cTalks ? (gTalks ? (area.width - gap) / 2 : area.width) : 0
        let gSpace = gTalks ? (cTalks ? (area.width - gap) / 2 : area.width) : 0
        if cTalks {
            say(claude, as: .claude, x: area.minX, width: cSpace, alignRight: false)
            regions.append((.claude, area.minX...(area.minX + cSpace)))
        }
        if gTalks {
            say(chatgpt, as: .chatgpt, x: area.maxX - gSpace, width: gSpace, alignRight: true)
            regions.append((.chatgpt, (area.maxX - gSpace)...area.maxX))
        }
    }

    /// Each pet's current phrase, the one before it and when it changed: the old one fades out,
    /// then the new one fades in, instead of words jumping.
    private struct Phrase { var title: String; var status: PetStatus; var since: Date; var previous: (String, PetStatus)? }
    private var phrases: [Pet: Phrase] = [:]
    private let fadeOut = 0.3, fadeIn = 0.5

    /// One pet's line: left-aligned next to Claude, right-aligned next to ChatGPT.
    private func say(_ s: PetStatus, as pet: Pet, x: CGFloat, width: CGFloat, alignRight: Bool) {
        let title = s.count > 1 && s.mood != .working ? "\(s.text) (\(s.count))" : s.text
        if var p = phrases[pet] {
            if p.title != title {
                phrases[pet] = Phrase(title: title, status: s, since: Date(), previous: (p.title, p.status))
            } else {
                p.status = s
                phrases[pet] = p
            }
        } else {
            phrases[pet] = Phrase(title: title, status: s, since: Date(), previous: nil)
        }
        let p = phrases[pet]!
        let t = Date().timeIntervalSince(p.since)
        // First the previous phrase fades out (if there was one), then the new one fades in.
        var shown = (title, s), alpha: CGFloat = 1
        if let prev = p.previous, t < fadeOut {
            shown = prev
            alpha = CGFloat(1 - t / fadeOut)
        } else if p.previous != nil || t < fadeIn {
            let tIn = p.previous != nil ? t - fadeOut : t
            alpha = CGFloat(min(1, max(0, tIn / fadeIn)))
        }
        let (text, st) = shown
        let used = min(width, StatusText.width(title: text, dots: st.dots, sub: st.sub))
        StatusText.draw(title: text, dots: st.dots, sub: st.sub, color: Palette.color(for: st.mood),
                        x: alignRight ? x + width - used : x, midY: bounds.midY, maxWidth: width, alpha: alpha)
    }

    private func drawCentered(title: String, dots: Int, sub: String, color: NSColor, in area: NSRect) {
        let total = min(area.width, StatusText.width(title: title, dots: dots, sub: sub))
        StatusText.draw(title: title, dots: dots, sub: sub, color: color,
                        x: area.midX - total / 2, midY: area.midY, maxWidth: area.width)
    }

    private func drawJoke(in area: NSRect) {
        let fade = CGFloat(min(1, Date().timeIntervalSince(jokeShownAt) / 0.6))      // a new meme fades in
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(white: 0.75, alpha: fade)]
        let str = NSAttributedString(string: joke, attributes: attrs)
        let w = str.size().width
        let y = (bounds.height - str.size().height) / 2
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: area).addClip()
        if w <= area.width - 8 {
            // Fits: show it centred for a while, then the next one.
            str.draw(at: NSPoint(x: area.midX - w / 2, y: y))
            if Date().timeIntervalSince(jokeCheckedAt) > 9 { nextJoke() }
        } else {
            let pos = area.maxX - jokeOffset
            str.draw(at: NSPoint(x: pos, y: y))
            if pos + w < area.minX { nextJoke() }
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// One phrase for the whole day (on by default) instead of a new one every few seconds.
    static var memeOfTheDay: Bool {
        get { UserDefaults.standard.object(forKey: "memeOfTheDay") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "memeOfTheDay") }
    }

    /// Picks the meme to show. Only a different meme fades in; the same meme of the day stays put.
    private func nextJoke() {
        let next = Jokes.current()
        jokeCheckedAt = Date()
        jokeOffset = 0
        if next != joke {
            joke = next
            jokeShownAt = Date()
        }
    }
    private var jokeCheckedAt = Date()

    // MARK: - Touches (Touch Bar) and mouse

    private func pet(at x: CGFloat) -> Pet? {
        regions.first { $0.1.contains(x) }?.0
    }

    private var holdFired = false
    private var touchX: CGFloat = 0

    /// Finger or mouse goes down: holding a pet (when details aren't open yet) shows its details.
    private func press(at x: CGFloat) {
        touchX = x
        heldPet = pet(at: x)
        holdFired = false
        holdTimer?.invalidate()
        if let p = heldPet, details == nil {
            holdTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.holdFired = true
                self.details = (p, Date().addingTimeInterval(6))
                self.needsDisplay = true
            }
        }
    }

    /// Finger or mouse comes up: a tap opens the pet's app, closes details or shows the next joke.
    private func release() {
        holdTimer?.invalidate()
        defer { heldPet = nil; holdFired = false }
        if holdFired { return }                              // that was a hold
        if details != nil { details = nil; needsDisplay = true; return }   // a tap closes details
        if let p = heldPet { onTap?(p); return }
        if let r = jokeRegion, r.contains(touchX) { nextJoke() }
    }

    private func cancelPress() {
        holdTimer?.invalidate()
        heldPet = nil
        holdFired = false
    }

    override func touchesBegan(with event: NSEvent) {
        guard let touch = event.touches(matching: .began, in: self).first else { return }
        press(at: touch.location(in: self).x)
    }

    override func touchesEnded(with event: NSEvent) { release() }
    override func touchesCancelled(with event: NSEvent) { cancelPress() }

    // Mouse: click and hold work like on the Touch Bar; dragging moves the mini-bar.
    private var downAt: NSPoint?
    private var dragged = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downAt = event.locationInWindow
        dragged = false
        press(at: convert(event.locationInWindow, from: nil).x)
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragged, let start = downAt else { return }
        let p = event.locationInWindow
        guard hypot(p.x - start.x, p.y - start.y) > 3 else { return }
        dragged = true
        cancelPress()
        window?.performDrag(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        defer { downAt = nil; dragged = false }
        if dragged { return }
        release()
    }
}
