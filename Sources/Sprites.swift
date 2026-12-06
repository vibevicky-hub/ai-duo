import Cocoa

/// Animation frames for each pet and state.
/// Custom PNGs in ~/Library/Application Support/TouchPets/characters named
/// `<pet>_<state>_<n>.png` (state: idle, work, wait, done) replace the placeholders.
final class Sprites {
    static let shared = Sprites()

    private var custom: [String: [NSImage]] = [:]
    /// Seconds each custom frame stays on screen (from animation.json next to the PNGs), same order as `custom`.
    private var durations: [String: [Double]] = [:]
    /// Where an animation starts over once it has played through (an index into `custom`): the chef opens
    /// the pot once and then keeps celebrating, instead of closing it and opening it again.
    private var loopStart: [String: Int] = [:]
    private var placeholders: [String: [NSImage]] = [:]
    private var scannedAt = Date.distantPast

    /// Seconds per frame for each state when no animation.json says otherwise.
    static func frameDuration(_ state: String) -> Double {
        switch state {
        case "work", "wait": return 0.16
        case "done": return 0.3
        default: return 0.45
        }
    }

    func frame(pet: Pet, state: String, time: TimeInterval, dim: Bool) -> NSImage {
        rescanIfNeeded()
        var key = "\(pet.rawValue)_\(state)"
        // A state that isn't drawn yet falls back to the pet's own idle drawing, then to the placeholder.
        if custom[key] == nil { key = "\(pet.rawValue)_idle" }
        guard let frames = custom[key], !frames.isEmpty else {
            let ph = placeholder(pet: pet, state: state, dim: dim)
            return ph[Int(time / Sprites.frameDuration(state)) % ph.count]
        }
        let d = durations[key] ?? Array(repeating: Sprites.frameDuration(state), count: frames.count)
        let total = d.reduce(0, +)
        let intro = d.prefix(min(loopStart[key] ?? 0, d.count - 1)).reduce(0, +)
        var t = time < total ? max(0, time)
              : total - intro > 0 ? intro + (time - intro).truncatingRemainder(dividingBy: total - intro) : 0
        for (i, len) in d.enumerated() {
            if t < len { return frames[i] }
            t -= len
        }
        return frames[frames.count - 1]
    }

    func reload() { scannedAt = .distantPast; dirStamps = [:] }

    /// Width / height of the pet's drawings (1 for square ones, 1.5 for the 90x60 chef).
    func aspect(_ pet: Pet) -> CGFloat {
        rescanIfNeeded()
        guard let img = (custom["\(pet.rawValue)_idle"] ?? custom.first { $0.key.hasPrefix(pet.rawValue + "_") }?.value)?.first,
              img.size.height > 0 else { return 1 }
        return min(1.6, img.size.width / img.size.height)
    }

    /// True when there are drawings for this pet in this state (shipped or in the user's folder).
    func hasFrames(_ pet: Pet, state: String) -> Bool {
        rescanIfNeeded()
        return custom["\(pet.rawValue)_\(state)"] != nil
    }

    private var dirStamps: [String: Date] = [:]

    private func rescanIfNeeded() {
        guard Date().timeIntervalSince(scannedAt) > 5 else { return }
        scannedAt = Date()
        // TOUCHPETS_BUNDLED_ONLY shows the drawings that ship with the app (for previews of the public version).
        let bundledOnly = ProcessInfo.processInfo.environment["TOUCHPETS_BUNDLED_ONLY"] != nil
        let dirs = [Paths.resource("characters"), bundledOnly ? nil : Paths.characters].compactMap { $0 }
        // Only re-read when a folder actually changed (a drawing added or removed).
        let stamps = dirs.map { ($0.path, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
        guard custom.isEmpty || stamps.contains(where: { dirStamps[$0.0] != $0.1 }) else { return }
        dirStamps = Dictionary(stamps, uniquingKeysWith: { a, _ in a })
        // Drawings shipped with the app first; the user's folder replaces them state by state.
        var mergedFrames: [String: [NSImage]] = [:]
        var mergedDurations: [String: [Double]] = [:]
        var mergedLoops: [String: Int] = [:]
        for dir in dirs {
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            let (timing, loopFrom) = Sprites.frameTimings(files.filter { $0.pathExtension.lowercased() == "json" })
            var found: [String: [(Int, NSImage, Double?)]] = [:]
            for url in files where url.pathExtension.lowercased() == "png" {
                let name = url.deletingPathExtension().lastPathComponent.lowercased()
                let parts = name.split(separator: "_")
                // Only frames: <pet>_<state>_<number>.png
                guard parts.count == 3, let n = Int(parts[2]), let image = NSImage(contentsOf: url) else { continue }
                found["\(parts[0])_\(parts[1])", default: []].append((n, image, timing[name]))
            }
            for (key, frames) in found {
                let sorted = frames.sorted { $0.0 < $1.0 }
                mergedFrames[key] = sorted.map { $0.1 }
                mergedLoops[key] = sorted.firstIndex { loopFrom.contains("\(key)_\($0.0)") }
                let state = String(key.split(separator: "_").last ?? "")
                mergedDurations[key] = sorted.map { $0.2 ?? Sprites.frameDuration(state) }
            }
        }
        // Never drop a pet's drawings just because a folder was briefly unreadable (for example while
        // the app itself is being replaced by a new version): keep what was already loaded.
        for pet in [Pet.claude.rawValue, Pet.chatgpt.rawValue]
        where !mergedFrames.keys.contains(where: { $0.hasPrefix(pet + "_") }) {
            for (key, frames) in custom where key.hasPrefix(pet + "_") {
                mergedFrames[key] = frames
                mergedDurations[key] = durations[key]
                mergedLoops[key] = loopStart[key]
            }
        }
        custom = mergedFrames
        durations = mergedDurations
        loopStart = mergedLoops
    }

    /// Reads frame durations from animation.json files: either {"frames": [{file, duration_ms}]}
    /// or {"animations": [{"frames": [...], "loop_from": file}, ...]}. Returns file name (no extension)
    /// -> seconds, and the frames an animation starts over from after its first play.
    private static func frameTimings(_ urls: [URL]) -> ([String: Double], Set<String>) {
        var out: [String: Double] = [:]
        var loops: Set<String> = []
        func take(_ frames: Any?) {
            for f in frames as? [[String: Any]] ?? [] {
                guard let file = f["file"] as? String, let ms = f["duration_ms"] as? Double else { continue }
                out[(file as NSString).deletingPathExtension.lowercased()] = ms / 1000
            }
        }
        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            take(obj["frames"])
            for a in obj["animations"] as? [[String: Any]] ?? [] {
                take(a["frames"])
                if let file = a["loop_from"] as? String { loops.insert((file as NSString).deletingPathExtension.lowercased()) }
            }
        }
        return (out, loops)
    }

    // MARK: - Placeholder pixel pets (15 x 15 grid, 2 pt per pixel = 30 pt tall)

    private enum Eyes { case open, closed, happy, side }

    private func placeholder(pet: Pet, state: String, dim: Bool) -> [NSImage] {
        let key = "\(pet.rawValue)_\(state)_\(dim)"
        if let cached = placeholders[key] { return cached }
        let body: NSColor = dim ? NSColor(white: 0.35, alpha: 1) :
            (pet == .claude ? NSColor(calibratedRed: 0.85, green: 0.47, blue: 0.34, alpha: 1)
                            : NSColor(calibratedRed: 0.16, green: 0.72, blue: 0.60, alpha: 1))
        // Different silhouettes so the two are easy to tell apart.
        let ears = pet == .claude
        var frames: [NSImage] = []
        switch state {
        case "work":
            for (dy, eyes) in [(0, Eyes.side), (1, .side), (2, .open), (1, .open)] {
                frames.append(drawPet(body, ears: ears, eyes: eyes, dy: dy, bang: false))
            }
        case "wait":
            for dy in [0, 2, 4, 2] {
                frames.append(drawPet(body, ears: ears, eyes: .open, dy: dy, bang: true))
            }
        case "done":
            frames = [drawPet(body, ears: ears, eyes: .happy, dy: 0, bang: false),
                      drawPet(body, ears: ears, eyes: .happy, dy: 1, bang: false)]
        default:
            let open = drawPet(body, ears: ears, eyes: dim ? .closed : .open, dy: 0, bang: false)
            let blink = drawPet(body, ears: ears, eyes: .closed, dy: 0, bang: false)
            frames = [open, open, open, open, open, open, blink]
        }
        placeholders[key] = frames
        return frames
    }

    private func drawPet(_ body: NSColor, ears: Bool, eyes: Eyes, dy: Int, bang: Bool) -> NSImage {
        let px: CGFloat = 2
        let image = NSImage(size: NSSize(width: 30, height: 30), flipped: true) { _ in
            func fill(_ x: Int, _ y: Int, _ w: Int = 1, _ h: Int = 1, _ c: NSColor) {
                c.setFill()
                NSRect(x: CGFloat(x) * px, y: CGFloat(y - dy) * px, width: CGFloat(w) * px, height: CGFloat(h) * px).fill()
            }
            // Body
            if ears {
                fill(3, 2, 2, 2, body); fill(10, 2, 2, 2, body)   // pointy ears
            } else {
                fill(7, 1, 1, 2, body); fill(6, 1, 3, 1, body)     // antenna tuft
            }
            fill(4, 3, 7, 1, body)
            fill(3, 4, 9, 1, body)
            fill(2, 5, 11, 6, body)
            fill(3, 11, 9, 1, body)
            fill(4, 12, 2, 2, body); fill(9, 12, 2, 2, body)   // feet

            let ink = NSColor.black
            switch eyes {
            case .open:
                fill(5, 6, 1, 2, ink); fill(9, 6, 1, 2, ink)
            case .side:
                fill(6, 6, 1, 2, ink); fill(10, 6, 1, 2, ink)
            case .closed:
                fill(4, 7, 2, 1, ink); fill(9, 7, 2, 1, ink)
            case .happy:
                fill(4, 7, 1, 1, ink); fill(5, 6, 1, 1, ink); fill(6, 7, 1, 1, ink)
                fill(8, 7, 1, 1, ink); fill(9, 6, 1, 1, ink); fill(10, 7, 1, 1, ink)
            }
            fill(6, 9, 3, 1, NSColor(white: 0, alpha: 0.55))     // mouth
            if bang {
                let amber = NSColor(calibratedRed: 0.98, green: 0.78, blue: 0.20, alpha: 1)
                fill(13, 1 + dy, 2, 4, amber)
                fill(13, 6 + dy, 2, 1, amber)
            }
            return true
        }
        return image
    }
}
