import AppKit

/// Çift Ctrl algılayıcı (alan adı `option` = hedef değiştirici, burada Ctrl) (saf mantık; test edilebilir).
/// Kural: Ctrl tek başına kısa basılıp bırakılır, 0,3 sn içinde tekrar; arada başka tuş/tık/değiştirici yok.
struct DoubleOption {
    static let gap = 0.3, maxHold = 0.3
    enum Ev { case flags(option: Bool, other: Bool), key, click }
    private var downAt: Double?
    private var lastUp: Double?
    private var second = false
    private var tainted = false

    mutating func reset() { downAt = nil; lastUp = nil; second = false; tainted = false }

    /// true dönerse tetiklendi.
    mutating func feed(_ e: Ev, at t: Double) -> Bool {
        switch e {
        case .key, .click:
            lastUp = nil; second = false
            if downAt != nil { tainted = true }
        case .flags(let opt, let other):
            if other { lastUp = nil; second = false; if downAt != nil { tainted = true }; return false }
            if opt {
                guard downAt == nil else { return false }
                downAt = t; tainted = false
                second = lastUp.map { t - $0 <= Self.gap } ?? false
            } else {                      // tüm değiştiriciler bırakıldı
                guard let d = downAt else { return false }
                downAt = nil
                if tainted || t - d > Self.maxHold { lastUp = nil; second = false; tainted = false; return false }
                if second { lastUp = nil; second = false; return true }
                lastUp = t
            }
        }
        return false
    }
}

@MainActor
final class HotKeyMonitor {
    private var det = DoubleOption()
    private var monitor: Any?
    var onTrigger: (() -> Void)?
    /// nil: yalnızca Ctrl. Değilse: yalnızca sağ Cmd (keyCode 54).
    let rightCmd: Bool
    init(rightCmd: Bool = false) { self.rightCmd = rightCmd }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) }
        }
    }

    private func handle(_ e: NSEvent) {
        let ev: DoubleOption.Ev
        switch e.type {
        case .flagsChanged:
            let m = e.modifierFlags.intersection([.command, .shift, .control, .option])
            if rightCmd {
                let on = m == .command && e.keyCode == 54
                ev = .flags(option: on, other: !on && !m.isEmpty)
            } else {
                ev = .flags(option: m == .control, other: m.contains(.control) ? m != .control : !m.isEmpty)
            }
            // m boş → opt=false, other=false → bırakma
        case .keyDown: ev = .key
        default: ev = .click
        }
        if det.feed(ev, at: e.timestamp) { onTrigger?() }
    }
}
