import Cocoa

/// Short pixel melodies when a pet calls you (permission or question) or has finished.
/// Each melody is a small WAV in Resources/sounds, made by tools/make-sounds.swift.
/// A file with the same name in ~/Library/Application Support/TouchPets/sounds replaces it.
enum Sounds {
    enum Event: String, CaseIterable { case calls, done }

    /// On by default; menu AI Duo → «Звуки» turns them off.
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "soundsOn") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "soundsOn") }
    }

    /// Which melody plays when (WAV name without .wav); an empty name means silence.
    static let choice: [String: String] = [
        "claude_calls": "tuk",       // Тук-тук
        "claude_done": "tse",        // Цеглинка
        "chatgpt_calls": "hei",      // Гей, шеф!
        "chatgpt_done": "kry",       // Кришечка
    ]

    static func title(_ pet: Pet, _ event: Event) -> String {
        Texts.label(pet) + (event == .calls ? tr(" кличе", " calls") : tr(" готово", " is done"))
    }

    private static var lastPlayed: [String: Date] = [:]
    private static var cache: [String: NSSound] = [:]

    /// A pet's mood changed: play its melody if this change deserves one.
    static func moodChanged(_ pet: Pet, from old: Mood, to new: Mood) {
        let calling: (Mood) -> Bool = { $0 == .permission || $0 == .question }
        if calling(new) && !calling(old) {
            play(pet, .calls)
        } else if new == .done && old != .done {
            play(pet, .done)
        }
    }

    static func play(_ pet: Pet, _ event: Event, preview: Bool = false) {
        let key = "\(pet.rawValue)_\(event.rawValue)"
        guard preview || enabled else { return log(key, "sounds are off") }
        guard let name = choice[key], !name.isEmpty else { return log(key, "silent by choice") }
        let now = Date()
        if !preview {
            // No rattling when a session flips back and forth, and quiet during video and calls.
            if let last = lastPlayed[key], now.timeIntervalSince(last) < 4 { return log(key, "too soon") }
            if FullScreen.somethingIsPlaying() { return log(key, "video or call, quiet") }
            lastPlayed[key] = now
        }
        guard let sound = sound(name) else { return log(key, "no file \(name).wav") }
        sound.stop()
        log(key, sound.play() ? "played \(name)" : "could not play \(name)")
    }

    /// Last 20 attempts in ~/Library/Application Support/TouchPets/sounds-log.txt, for troubleshooting.
    private static var recent: [String] = []
    private static func log(_ key: String, _ what: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        recent.append(f.string(from: Date()) + "  " + key + ": " + what)
        if recent.count > 20 { recent.removeFirst(recent.count - 20) }
        try? (recent.joined(separator: "\n") + "\n").write(
            to: Paths.support.appendingPathComponent("sounds-log.txt"), atomically: true, encoding: .utf8)
    }

    private static func sound(_ name: String) -> NSSound? {
        let own = Paths.support.appendingPathComponent("sounds/\(name).wav")
        let url = FileManager.default.fileExists(atPath: own.path) ? own : Paths.resource("sounds/\(name).wav")
        guard let url else { return nil }
        let key = url.path
        if let s = cache[key] { return s }
        let s = NSSound(contentsOf: url, byReference: true)
        s?.volume = 1.0
        cache[key] = s
        return s
    }
}
