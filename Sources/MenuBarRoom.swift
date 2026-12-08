import Cocoa
import ApplicationServices

/// How much of the menu bar is free on each side of the notch, so the pets beside it never sit on
/// top of a menu or a menu bar icon. Read through Accessibility, positions only (never any names):
/// the menus of the app in front, and the menu bar icons of every app. Without the permission it
/// can't be read, and the answer is nil.
final class MenuBarRoom {
    private let queue = DispatchQueue(label: "ai-duo.menubar-room", qos: .utility)
    private var busy = false
    /// Apps that have menu bar icons; all apps are looked at again every 20 seconds.
    private var withIcons: [pid_t] = []
    private var lookedAtAllAt = Date.distantPast

    /// Calls back on the main thread with the free width left and right of the notch (in points).
    func measure(notchLeft: CGFloat, notchRight: CGFloat, barHeight: CGFloat, screenWidth: CGFloat,
                 done: @escaping ((left: CGFloat, right: CGFloat)?) -> Void) {
        guard !busy else { return }
        guard AXIsProcessTrusted() else { done(nil); return }
        busy = true
        let me = ProcessInfo.processInfo.processIdentifier
        let front = NSWorkspace.shared.menuBarOwningApplication?.processIdentifier.nonZero.flatMap { $0 == me ? nil : $0 }
        let all: [pid_t]? = Date().timeIntervalSince(lookedAtAllAt) > 20
            ? NSWorkspace.shared.runningApplications.map(\.processIdentifier).filter { $0 != me } : nil
        if all != nil { lookedAtAllAt = Date() }
        let known = withIcons
        queue.async { [weak self] in
            var leftEdge: CGFloat = 0, rightEdge = screenWidth
            func take(_ frames: [CGRect]) {
                // Only what is in the menu bar row (AX positions count from the top of the screen).
                for f in frames where f.width > 0 && f.minY < barHeight - 2 {
                    if f.maxX <= notchLeft + 2 { leftEdge = max(leftEdge, f.maxX) }
                    else if f.minX >= notchRight - 2 { rightEdge = min(rightEdge, f.minX) }
                    // Anything hidden under the notch itself can't be seen, so it isn't in the way.
                }
            }
            if let front { take(Self.frames(pid: front, bar: kAXMenuBarAttribute)) }
            var found: [pid_t] = []
            for pid in all ?? known {
                let f = Self.frames(pid: pid, bar: "AXExtrasMenuBar")
                if !f.isEmpty { found.append(pid) }
                take(f)
            }
            let free = (left: max(0, notchLeft - leftEdge), right: max(0, rightEdge - notchRight))
            DispatchQueue.main.async {
                guard let self else { return }
                if all != nil || !found.isEmpty { self.withIcons = found }
                self.busy = false
                done(free)
            }
        }
    }

    /// Frames of the items in one app's menu bar (its menus, or its menu bar icons).
    private static func frames(pid: pid_t, bar: String) -> [CGRect] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, bar as CFString, &value) == .success,
              let barValue = value, CFGetTypeID(barValue) == AXUIElementGetTypeID() else { return [] }
        let menuBar = barValue as! AXUIElement
        AXUIElementSetMessagingTimeout(menuBar, 0.1)
        var kids: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &kids) == .success,
              let items = kids as? [AXUIElement] else { return [] }
        var out: [CGRect] = []
        for item in items.prefix(60) {
            var p: CFTypeRef?, s: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &p) == .success,
                  AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &s) == .success,
                  let pv = p, let sv = s,
                  CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID() else { continue }
            var point = CGPoint.zero, size = CGSize.zero
            AXValueGetValue(pv as! AXValue, .cgPoint, &point)
            AXValueGetValue(sv as! AXValue, .cgSize, &size)
            out.append(CGRect(origin: point, size: size))
        }
        return out
    }
}

private extension pid_t {
    var nonZero: pid_t? { self > 0 ? self : nil }
}
