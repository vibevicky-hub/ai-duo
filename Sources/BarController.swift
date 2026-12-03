import Cocoa

/// Shows our bar on the Touch Bar over every app, with the normal Control Strip
/// (brightness, volume) kept on the right and a pet button in it to hide or show the bar.
final class BarController: NSObject, NSTouchBarDelegate {
    static let trayId = NSTouchBarItem.Identifier("com.touchpets.tray")
    static let mainId = NSTouchBarItem.Identifier("com.touchpets.main")

    /// Space between the close box and the Control Strip on a 13" MacBook Pro.
    static let mainWidth: CGFloat = 600
    let petView = PetBarView(frame: NSRect(x: 0, y: 0, width: mainWidth, height: 30))
    private(set) var visible = false
    private var trayItem: NSCustomTouchBarItem!
    private var trayButton: NSButton!

    private lazy var touchBar: NSTouchBar = {
        let bar = NSTouchBar()
        bar.delegate = self
        bar.defaultItemIdentifiers = [Self.mainId]
        return bar
    }()

    func setup() {
        DFR.showCloseBox(false)
        trayButton = NSButton(image: trayImage(), target: self, action: #selector(toggle))
        trayButton.bezelColor = .clear
        trayItem = NSCustomTouchBarItem(identifier: Self.trayId)
        trayItem.view = trayButton
        NSTouchBarItem.addSystemTrayItem(trayItem)
        DFR.setControlStripPresence(Self.trayId, true)
        show()
    }

    func teardown() {
        NSTouchBar.dismissSystemModal(touchBar)
        DFR.setControlStripPresence(Self.trayId, false)
        NSTouchBarItem.removeSystemTrayItem(trayItem)
    }

    /// You hid it on purpose (menu or the paw in the Control Strip): it stays hidden until you show it.
    private(set) var userHidden = false
    /// Hidden for a while by "Коли показувати" (a video is playing, nobody needs you…).
    var policyHidden = false { didSet { if policyHidden != oldValue { apply() } } }

    private func present() {
        // placement 0 keeps the system Control Strip (brightness, volume…) visible.
        NSTouchBar.presentSystemModal(touchBar, placement: 0, systemTrayItemIdentifier: Self.trayId)
        visible = true
    }

    private func apply() {
        if userHidden || policyHidden {
            NSTouchBar.minimizeSystemModal(touchBar)
            visible = false
        } else {
            present()
        }
    }

    func show() { userHidden = false; apply() }
    func hide() { userHidden = true; apply() }

    /// Other things (the ✕ button, emoji picker, screenshots, Siri…) can push our bar off the Touch Bar
    /// and macOS doesn't bring it back. Called when you switch apps and every few seconds: puts it back
    /// unless you or the show policy hid it.
    func reassert() {
        guard !userHidden && !policyHidden else { return }
        present()
    }

    @objc func toggle() { userHidden ? show() : hide() }

    /// The Control Strip button: the AI Duo pair, with a little dot when someone needs you.
    func setAttention(_ on: Bool) {
        guard let trayButton, attention != on else { return }
        attention = on
        trayButton.image = Brand.controlStrip(alert: on)       // the pair gets a little dot
    }
    private var attention = false

    private func trayImage() -> NSImage {
        Brand.controlStrip()
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case Self.mainId:
            let item = NSCustomTouchBarItem(identifier: identifier)
            petView.translatesAutoresizingMaskIntoConstraints = false
            petView.widthAnchor.constraint(equalToConstant: Self.mainWidth).isActive = true
            petView.heightAnchor.constraint(equalToConstant: 30).isActive = true
            item.view = petView
            return item
        default:
            return nil
        }
    }
}

/// C functions from the private DFRFoundation framework, looked up at runtime.
enum DFR {
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LAZY)

    static func setControlStripPresence(_ id: NSTouchBarItem.Identifier, _ present: Bool) {
        typealias Fn = @convention(c) (CFString, Bool) -> Void
        guard let sym = dlsym(handle, "DFRElementSetControlStripPresenceForIdentifier") else { return }
        unsafeBitCast(sym, to: Fn.self)(id.rawValue as CFString, present)
    }

    static func showCloseBox(_ show: Bool) {
        typealias Fn = @convention(c) (Bool) -> Void
        guard let sym = dlsym(handle, "DFRSystemModalShowsCloseBoxWhenFrontMost") else { return }
        unsafeBitCast(sym, to: Fn.self)(show)
    }
}
