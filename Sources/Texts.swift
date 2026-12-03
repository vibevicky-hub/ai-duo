import Foundation

/// Phrases and memes built into the app: texts.txt (Ukrainian) or texts-en.txt (English).
/// They come with each version of the app and can't be edited by the person using it.
enum Texts {
    private static var cache: [String: [String]] = [:]
    private static var loadedAt: Date?
    private static var loadedFrom: URL?
    private static var counters: [String: Int] = [:]

    static func lines(_ key: String) -> [String] {
        reloadIfChanged()
        return cache[key] ?? []
    }

    /// Next phrase for a section, cycling through them in a shuffled order.
    static func next(_ key: String, fallback: String) -> String {
        let all = lines(key)
        guard !all.isEmpty else { return fallback }
        let n = counters[key, default: Int.random(in: 0..<all.count)]
        counters[key] = n + 1
        return all[n % all.count]
    }

    /// What the pet stands for in menus and details.
    static func label(_ pet: Pet) -> String { pet == .claude ? "Claude" : "ChatGPT" }

    /// The same phrase all day long. The choice is remembered, so adding or removing phrases
    /// doesn't swap today's meme; the next day brings the one after it in the list.
    static func ofTheDay(_ key: String, fallback: String) -> String {
        let all = lines(key)
        guard !all.isEmpty else { return fallback }
        let d = UserDefaults.standard
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let today = f.string(from: Date())
        let lang = Lang.current == .uk ? "" : ".en"          // each language keeps its own meme of the day
        let dayKey = "ofTheDay.\(key)\(lang).date", textKey = "ofTheDay.\(key)\(lang).text"
        let previous = d.string(forKey: textKey)
        if d.string(forKey: dayKey) == today, let p = previous, all.contains(p) { return p }
        // A new day (or today's meme was deleted): take the one after yesterday's.
        let next: String
        if let p = previous, let i = all.firstIndex(of: p) { next = all[(i + 1) % all.count] }
        else { next = all[(Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0) % all.count] }
        d.set(today, forKey: dayKey)
        d.set(next, forKey: textKey)
        return next
    }

    private static func reloadIfChanged() {
        guard let url = Paths.resource(Lang.current.textsFile) else { return }
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if url == loadedFrom, let loadedAt, let modified, modified <= loadedAt, !cache.isEmpty { return }
        loadedAt = Date()
        loadedFrom = url
        counters = [:]
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return }
        var result: [String: [String]] = [:]
        var section = ""
        for line in raw.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") { continue }
            if t.hasPrefix("[") && t.hasSuffix("]") {
                section = String(t.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                continue
            }
            result[section, default: []].append(t)
        }
        cache = result
    }
}
