import Cocoa
import CryptoKit
import Security

/// New versions. Shortly after start, and then every six hours, AI Duo asks GitHub which release
/// is the newest (only that question goes out, nothing about you). When it is newer than this copy,
/// the menu bar icon gets a small blue arrow and the menu offers the update at the top.
///
/// How it installs depends on how AI Duo came to this Mac:
///   - from the disk image: the new image is downloaded and checked (GitHub's checksum, and the same
///     AI Duo signature as this copy), the app is swapped in place and opens again;
///   - with Homebrew: Homebrew builds the new version, as it did the first time;
///   - anything else (a copy someone built, or one still on the disk image): the release page opens.
final class Updater {
    static let shared = Updater()
    static let repo = "vibevicky-hub/ai-duo"
    static let formula = "vibevicky-hub/tap/ai-duo"

    struct Release {
        let version: String
        let page: URL
        let diskImage: URL?
        let sha256: String?
    }

    enum Way { case diskImage, homebrew(brew: String, app: String), byHand }

    enum Problem: LocalizedError {
        case noDownload, download, checksum, signature, version, diskImage, homebrew, homebrewNotYet
        var errorDescription: String? {
            switch self {
            case .noDownload: return tr("У новому випуску немає образу диска для завантаження.", "The new release has no disk image to download.")
            case .download: return tr("Не вдалося завантажити оновлення. Перевір інтернет і спробуй ще раз.", "Couldn't download the update. Check the internet connection and try again.")
            case .checksum: return tr("Завантажений файл не збігається з тим, що на GitHub, тому AI Duo його не встановив.", "The downloaded file doesn't match the one on GitHub, so AI Duo didn't install it.")
            case .signature: return tr("Нова версія підписана не так, як ця, тому AI Duo її не встановив.", "The new version isn't signed the same way as this one, so AI Duo didn't install it.")
            case .version: return tr("У завантаженому файлі не та версія, тому AI Duo її не встановив.", "The downloaded file holds a different version, so AI Duo didn't install it.")
            case .diskImage: return tr("Не вдалося відкрити завантажений образ диска.", "Couldn't open the downloaded disk image.")
            case .homebrew: return tr("Homebrew не зміг оновити AI Duo. Подробиці у файлі ", "Homebrew couldn't update AI Duo. The details are in ") + Updater.log.path
            case .homebrewNotYet: return tr("Homebrew ще не бачить нової версії. Спробуй трохи пізніше.", "Homebrew doesn't see the new version yet. Try again a bit later.")
            }
        }
    }

    /// What Homebrew printed during the last update, for when something goes wrong.
    static let log = Paths.support.appendingPathComponent("update.log")

    private(set) var latest: Release?
    /// What is happening right now, for the menu (nil when nothing is).
    private(set) var busy: String?
    private var timer: Timer?
    private var testOffered = false

    var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    /// A release newer than this copy, if there is one.
    var available: Release? { latest.flatMap { Self.isNewer($0.version, than: current) ? $0 : nil } }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.check() }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: - Asking GitHub

    /// Asks GitHub for the newest release; `then` gets it (nil if GitHub couldn't be reached).
    func check(then: ((Release?) -> Void)? = nil) {
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest") else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("AI-Duo/\(current)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let release = ok ? data.flatMap(Self.parse) : nil
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let r = release {
                    let news = self.latest?.version != r.version
                    self.latest = r
                    if news { Timeline.note("update check: newest is \(r.version), this is \(self.current)") }
                } else {
                    Timeline.note("update check: GitHub couldn't be reached")
                }
                then?(release)
                // For tests: an answer from outside installs (or not) without a window.
                if ProcessInfo.processInfo.environment["TOUCHPETS_UPDATE_ANSWER"] != nil, !self.testOffered, self.available != nil {
                    self.testOffered = true
                    self.offer()
                }
            }
        }.resume()
    }

    static func parse(_ data: Data) -> Release? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String,
              obj["draft"] as? Bool != true, obj["prerelease"] as? Bool != true,
              let page = (obj["html_url"] as? String).flatMap(URL.init(string:)), page.host == "github.com" else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard version.range(of: #"^\d+(\.\d+)*$"#, options: .regularExpression) != nil else { return nil }
        let assets = obj["assets"] as? [[String: Any]] ?? []
        let image = assets.first { $0["name"] as? String == "AI-Duo-\(version).dmg" }
        let link = (image?["browser_download_url"] as? String).flatMap(URL.init(string:))
        let digest = (image?["digest"] as? String).flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)).lowercased() : nil }
        return Release(version: version, page: page, diskImage: link?.host == "github.com" ? link : nil, sha256: digest)
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    // MARK: - How this copy can be updated

    static var way: Way {
        let path = Bundle.main.bundlePath
        if let r = path.range(of: "/Cellar/ai-duo/") {
            let prefix = String(path[..<r.lowerBound])
            let brew = prefix + "/bin/brew"
            return FileManager.default.isExecutableFile(atPath: brew) ? .homebrew(brew: brew, app: prefix + "/opt/ai-duo/AI Duo.app") : .byHand
        }
        let target = Bundle.main.bundleURL
        guard LoginItem.isInstalled, signedWithCertificate,
              FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path),
              FileManager.default.isWritableFile(atPath: target.path) else { return .byHand }
        return .diskImage
    }

    /// True when this copy carries the AI Duo signature (not just the plain local one a self-built
    /// copy gets). Only then can a download be checked against it.
    private static var signedWithCertificate: Bool {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess, let c = code,
              SecCodeCopySigningInformation(c, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let certificates = (info as NSDictionary?)?[kSecCodeInfoCertificates as String] as? [Any] else { return false }
        return !certificates.isEmpty
    }

    // MARK: - Offering and installing

    /// The question before updating, then the update itself.
    func offer() {
        guard busy == nil, let r = available else { return }
        let way = Self.way
        let alert = Self.question(version: r.version, current: current, way: way)
        let answer: String
        if let given = ProcessInfo.processInfo.environment["TOUCHPETS_UPDATE_ANSWER"] {
            answer = given                                         // for tests: no window
        } else {
            NSApp.activate(ignoringOtherApps: true)
            let pressed = alert.runModal()
            if case .byHand = way {
                answer = pressed == .alertFirstButtonReturn ? "page" : "later"
            } else {
                answer = pressed == .alertFirstButtonReturn ? "update" : pressed == .alertSecondButtonReturn ? "page" : "later"
            }
        }
        let how: String
        switch way {
        case .diskImage: how = "from the disk image"
        case .homebrew: how = "with Homebrew"
        case .byHand: how = "by hand"
        }
        Timeline.note("update to \(r.version) offered (\(how)): \(answer)")
        switch answer {
        case "update": install(r, way: way)
        case "page": NSWorkspace.shared.open(r.page)
        default: break
        }
    }

    /// The window that asks before updating (also drawn by --render-update).
    static func question(version: String, current: String, way: Way) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = tr("Оновити AI Duo до \(version)?", "Update AI Duo to \(version)?")
        let now = tr("Зараз у тебе \(current). ", "You have \(current) now. ")
        switch way {
        case .diskImage:
            alert.informativeText = now + tr("AI Duo завантажить нову версію з GitHub, перевірить її і перезапуститься. Це кілька секунд, налаштування й підключення залишаться.",
                                             "AI Duo will download the new version from GitHub, check it and restart. It takes a few seconds; your settings and connections stay.")
        case .homebrew:
            alert.informativeText = now + tr("AI Duo встановлений через Homebrew, тож оновить його Homebrew: збере нову версію на цьому Mac (кілька хвилин), а тоді AI Duo перезапуститься. Налаштування й підключення залишаться.",
                                             "AI Duo was installed with Homebrew, so Homebrew updates it: it builds the new version on this Mac (a few minutes), then AI Duo restarts. Your settings and connections stay.")
        case .byHand:
            alert.informativeText = now + tr("Цю копію AI Duo не вийде оновити автоматично. Відкрий сторінку випуску, завантаж звідти образ диска й перетягни AI Duo в «Програми», як першого разу.",
                                             "This copy of AI Duo can't update itself. Open the release page, download the disk image there and drag AI Duo into Applications, as the first time.")
        }
        if case .byHand = way {
            alert.addButton(withTitle: tr("Відкрити сторінку", "Open the page"))
        } else {
            alert.addButton(withTitle: tr("Оновити", "Update"))
            alert.addButton(withTitle: tr("Що нового", "What's new"))
        }
        alert.addButton(withTitle: tr("Пізніше", "Later"))
        return alert
    }

    private func install(_ r: Release, way: Way) {
        switch way {
        case .byHand:
            NSWorkspace.shared.open(r.page)
            return
        case .diskImage:
            busy = tr("Завантажую оновлення \(r.version)…", "Downloading the update \(r.version)…")
        case .homebrew:
            busy = tr("Оновлюю через Homebrew… (кілька хвилин)", "Updating with Homebrew… (a few minutes)")
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result<URL, Error> {
                switch way {
                case .homebrew(let brew, let app): return try Self.updateWithHomebrew(brew: brew, app: app, version: r.version)
                default: return try Self.updateFromDiskImage(r) { step in DispatchQueue.main.async { self.busy = step } }
                }
            }
            DispatchQueue.main.async {
                switch result {
                case .success(let app):
                    Timeline.note("updated to \(r.version), opening it again")
                    Self.reopen(app)
                case .failure(let error):
                    self.busy = nil
                    Timeline.note("update to \(r.version) failed: \(error.localizedDescription)")
                    self.tellFailed(error, page: r.page)
                }
            }
        }
    }

    private func tellFailed(_ error: Error, page: URL) {
        guard ProcessInfo.processInfo.environment["TOUCHPETS_UPDATE_ANSWER"] == nil else { return }
        let alert = NSAlert()
        alert.messageText = tr("Не вдалося оновити AI Duo", "Couldn't update AI Duo")
        alert.informativeText = error.localizedDescription + "\n\n"
            + tr("Нову версію можна завантажити й вручну, зі сторінки випуску.", "You can also download the new version by hand from the release page.")
        alert.addButton(withTitle: tr("Відкрити сторінку", "Open the page"))
        alert.addButton(withTitle: tr("Закрити", "Close"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(page) }
    }

    /// "Перевірити оновлення" in the menu: asks GitHub now and says what it found.
    func checkByHand() {
        check { [weak self] release in
            guard let self = self else { return }
            if self.available != nil { self.offer(); return }
            let alert = NSAlert()
            if release == nil {
                alert.messageText = tr("Не вдалося зв'язатися з GitHub", "Couldn't reach GitHub")
                alert.informativeText = tr("Перевір інтернет і спробуй ще раз.", "Check the internet connection and try again.")
            } else {
                alert.messageText = tr("У тебе остання версія AI Duo", "You have the latest AI Duo")
                alert.informativeText = tr("Версія \(self.current).", "Version \(self.current).")
            }
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    // MARK: - The steps

    private static func updateFromDiskImage(_ r: Release, step: @escaping (String) -> Void) throws -> URL {
        guard let link = r.diskImage else { throw Problem.noDownload }
        let fm = FileManager.default
        let target = Bundle.main.bundleURL
        // A folder on the same disk as the app, so the swap at the end is a single move.
        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
        defer { try? fm.removeItem(at: work) }

        let image = work.appendingPathComponent("AI-Duo-\(r.version).dmg")
        try download(link, to: image)
        if let want = r.sha256 {
            let got = SHA256.hash(data: try Data(contentsOf: image)).map { String(format: "%02x", $0) }.joined()
            guard got == want else { throw Problem.checksum }
        }

        step(tr("Встановлюю оновлення \(r.version)…", "Installing the update \(r.version)…"))
        let mount = work.appendingPathComponent("mount")
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        guard run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-quiet", "-mountpoint", mount.path, image.path]) else {
            throw Problem.diskImage
        }
        defer { _ = run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path]) }
        let fresh = work.appendingPathComponent("AI Duo.app")
        guard run("/usr/bin/ditto", [mount.appendingPathComponent("AI Duo.app").path, fresh.path]) else { throw Problem.diskImage }

        try verify(fresh, version: r.version)
        _ = try fm.replaceItemAt(target, withItemAt: fresh)
        return target
    }

    /// The new copy must carry the same signature as this one (the same AI Duo key), the same
    /// name and the version GitHub promised.
    private static func verify(_ app: URL, version: String) throws {
        var mine: SecStaticCode?, theirs: SecStaticCode?, requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &mine) == errSecSuccess, let me = mine,
              SecCodeCopyDesignatedRequirement(me, [], &requirement) == errSecSuccess, let req = requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &theirs) == errSecSuccess, let them = theirs,
              SecStaticCodeCheckValidity(them, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), req) == errSecSuccess
        else { throw Problem.signature }
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              info?["CFBundleShortVersionString"] as? String == version else { throw Problem.version }
    }

    private static func download(_ link: URL, to file: URL) throws {
        var outcome: Error? = Problem.download
        let done = DispatchSemaphore(value: 0)
        let request = URLRequest(url: link, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        URLSession.shared.downloadTask(with: request) { temp, response, _ in
            if let temp = temp, (response as? HTTPURLResponse)?.statusCode == 200 {
                do { try FileManager.default.moveItem(at: temp, to: file); outcome = nil } catch { outcome = error }
            }
            done.signal()
        }.resume()
        done.wait()
        if let e = outcome { throw e }
    }

    private static func updateWithHomebrew(brew: String, app: String, version: String) throws -> URL {
        var env = ProcessInfo.processInfo.environment
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"                      // the update just before is enough
        try? FileManager.default.removeItem(at: log)
        guard run(brew, ["update"], env: env, log: log),
              run(brew, ["upgrade", formula], env: env, log: log) else { throw Problem.homebrew }
        // Homebrew's shortcut now leads to the newest version it has.
        let info = NSDictionary(contentsOfFile: app + "/Contents/Info.plist")
        guard let built = info?["CFBundleShortVersionString"] as? String, !isNewer(version, than: built) else { throw Problem.homebrewNotYet }
        return URL(fileURLWithPath: app)
    }

    @discardableResult
    private static func run(_ tool: String, _ args: [String], env: [String: String]? = nil, log: URL? = nil) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        if let env = env { p.environment = env }
        var out = FileHandle.nullDevice
        if let log = log {
            if !FileManager.default.fileExists(atPath: log.path) { FileManager.default.createFile(atPath: log.path, contents: nil) }
            if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); out = h }
        }
        p.standardOutput = out
        p.standardError = out
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Quits and opens `app` once this copy is gone.
    private static func reopen(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\"",
                       "sh", String(getpid()), app.path]
        try? p.run()
        NSApp.terminate(nil)
    }
}
