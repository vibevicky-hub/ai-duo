import Cocoa

extension Mood {
    /// The four moods the animations know about.
    var mascot: MascotMood {
        switch self {
        case .off, .idle: return .idle
        case .working: return .working
        case .permission, .question: return .waiting
        case .done: return .done
        }
    }
}

/// Seconds since each pet entered its current animation, shared by every display so the
/// Touch Bar, the notch and the menu bar stay in step.
final class MoodClock {
    static let shared = MoodClock()
    private var state: [Pet: (MascotMood, Date)] = [:]

    func elapsed(_ pet: Pet, _ mood: MascotMood) -> Double {
        if let s = state[pet], s.0 == mood { return Date().timeIntervalSince(s.1) }
        state[pet] = (mood, Date())
        return 0
    }

    /// Ties an animation to when the current job really started (Claude's task, ChatGPT's answer),
    /// so a short pause for permission doesn't make Claude start a brand new tower.
    func anchor(_ pet: Pet, _ mood: MascotMood, at start: Date) {
        state[pet] = (mood, start)
    }

    /// For preview renders: pretend the pet has been in this mood for a while.
    func pretend(_ pet: Pet, _ mood: MascotMood, elapsed: Double) {
        state[pet] = (mood, Date().addingTimeInterval(-elapsed))
    }
}

/// Draws a pet into a rect of a flipped (top-down) context.
/// Claude: the original touchbar-claude mascot, unless you put your own Claude drawings
/// in the characters folder. ChatGPT: its PNG frames plus the same "?" and confetti.
enum PetPainter {
    static let mint = CGColor(srgbRed: 0xF4 / 255.0, green: 0xF1 / 255.0, blue: 0xEA / 255.0, alpha: 1)   // light "?" that suits any ChatGPT drawing

    /// Width a pet needs for a given height (Claude's scene is wider than its body).
    static func width(_ pet: Pet, height: CGFloat, compact: Bool) -> CGFloat {
        guard pet == .claude else { return height * Sprites.shared.aspect(.chatgpt) }
        return height * (compact ? 1.5 : 2.4)
    }

    static func draw(_ pet: Pet, mood: Mood, in rect: CGRect, compact: Bool) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let t = MoodClock.shared.elapsed(pet, mood.mascot)
        c.saveGState()
        if mood == .off { c.setAlpha(0.45) }
        // Claude: a drawn animation for this state if there is one (e.g. the brick "work"),
        // otherwise the original touchbar-claude animation.
        if pet == .claude && !Sprites.shared.hasFrames(.claude, state: mood.spriteState) {
            MascotRenderer.draw(c, bounds: rect, scene: MascotScene(mood: mood.mascot, t: t), compact: compact)
        } else {
            // `t` restarts at 0 whenever the pet changes state, so each animation plays from its start.
            let image = Sprites.shared.frame(pet: pet, state: mood.spriteState, time: t, dim: mood == .off)
            let side = rect.height
            let w = image.size.height > 0 ? min(rect.width, side * image.size.width / image.size.height) : side
            // The borrowed "?" and confetti only suit square drawings; wide ones (the chef)
            // bring their own props.
            let effects = !compact && pet == .chatgpt && Sprites.shared.aspect(.chatgpt) < 1.15
            // Confetti flies behind the pet (as in the original); the "?" floats in front.
            if effects && mood.mascot == .done {
                MascotRenderer.drawEffects(c, bounds: rect, mood: .done, t: t, tint: mint)
            }
            image.draw(in: NSRect(x: rect.minX, y: rect.minY, width: w, height: side), from: .zero,
                       operation: .sourceOver, fraction: 1, respectFlipped: true,
                       hints: [.interpolation: NSImageInterpolation.none.rawValue])
            if effects && mood.mascot == .waiting {
                MascotRenderer.drawEffects(c, bounds: rect, mood: .waiting, t: t, tint: mint)
            }
        }
        c.restoreGState()
    }

    /// The pets whose AI is open, side by side, for the menu bar (the paw when neither is).
    static func menuBarImage(claude: Mood, chatgpt: Mood, height h: CGFloat = 18) -> NSImage {
        let shown = [(Pet.claude, claude), (Pet.chatgpt, chatgpt)].filter { $0.1 != .off }
        guard !shown.isEmpty else {
            return Brand.menuBar()
        }
        let gap: CGFloat = 10                                  // a little room between the two
        let widths = shown.map { width($0.0, height: h, compact: true) }
        let total = widths.reduce(0, +) + CGFloat(shown.count - 1) * gap
        return NSImage(size: NSSize(width: total, height: h), flipped: true) { _ in
            NSGraphicsContext.current?.imageInterpolation = .none
            var x: CGFloat = 0
            for (i, (pet, mood)) in shown.enumerated() {
                draw(pet, mood: mood, in: NSRect(x: x, y: 0, width: widths[i], height: h), compact: true)
                x += widths[i] + gap
            }
            return true
        }
    }

    /// A small picture of the pet for menus and the menu bar.
    static func image(_ pet: Pet, mood: Mood, height: CGFloat) -> NSImage {
        let w = width(pet, height: height, compact: true)
        return NSImage(size: NSSize(width: w, height: height), flipped: true) { r in
            NSGraphicsContext.current?.imageInterpolation = .none
            draw(pet, mood: mood, in: r, compact: true)
            return true
        }
    }
}
