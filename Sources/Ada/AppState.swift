import SwiftUI

import AppKit

extension Module {
    @MainActor static var musicBundle = "com.apple.Music"
    /// Kurulu uygulamanın gerçek ikonu (çalışma anında); yoksa nil → SF Symbol.
    @MainActor static var iconCache: [Module: NSImage] = [:]
    @MainActor var appIcon: NSImage? {
        if let c = Module.iconCache[self] { return c }
        let ws = NSWorkspace.shared
        var path: String?
        switch self {
        case .claude: path = ws.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")?.path
        case .music: path = ws.urlForApplication(withBundleIdentifier: Module.musicBundle)?.path
        case .downloads: path = NSHomeDirectory() + "/Downloads"
        case .calendar: path = ws.urlForApplication(withBundleIdentifier: "com.apple.iCal")?.path
        case .clipboard, .timer, .shelf: path = nil
        }
        guard let p = path, FileManager.default.fileExists(atPath: p) else { return nil }
        let img = ws.icon(forFile: p); img.size = NSSize(width: 24, height: 24)
        Module.iconCache[self] = img
        return img
    }
}

enum Module: String, CaseIterable {
    case claude, music, clipboard, downloads, calendar, timer, shelf
    var symbol: String {
        switch self {
        case .claude: "sparkle"
        case .music: "music.note"
        case .clipboard: "doc.on.clipboard"
        case .downloads: "arrow.down.circle"
        case .calendar: "calendar"
        case .timer: "timer"
        case .shelf: "tray.full.fill"
        }
    }
    var label: String {
        switch self {
        case .claude: "Claude"
        case .music: L("Müzik", "Music")
        case .clipboard: "Pano"
        case .downloads: L("İndirilenler", "Downloads")
        case .calendar: "Takvim"
        case .timer: L("Pomodoro", "Pomodoro")
        case .shelf: L("Dosya rafı", "File shelf")
        }
    }
}

/// Adanın altında bekleyen izin isteği (İzin ver / Reddet).
struct AIRequest: Identifiable {
    let id = UUID()
    let tool: String, title: String, detail: String
    var name = ""
    let box: DecisionBox
}

/// Sohbet / yapay zekâ uygulamaları: bilinen paket kimlikleri veya ad eşleşmesi.
enum AIApps {
    static let ids: Set<String> = ["com.anthropic.claudefordesktop", "com.openai.chat", "com.openai.codex", "com.google.GeminiMacOS", "com.deepseek.chat", "ai.x.grok"]
    static let names = ["claude", "chatgpt", "gemini", "deepseek", "grok"]
    static func matches(_ a: NSRunningApplication) -> Bool {
        guard a.activationPolicy == .regular else { return false }
        if let id = a.bundleIdentifier, ids.contains(id) { return true }
        let n = (a.localizedName ?? "").lowercased()
        return !n.contains("duet") && names.contains(where: { n == $0 || n.hasPrefix($0 + " ") })
    }
}

/// Adadaki ikonlar; her biri ayarlardan açılıp kapatılır (UserDefaults "island.show.<ad>", varsayılan açık).
enum Slot: String, CaseIterable {
    case ai, clip, ask, folder, tools, templates, cpu, ram
    // Modüller: yalnızca aktifken görünür (müzik çalıyor, toplantı yakın, sayaç çalışıyor, raf dolu...).
    case music, calendar, timer, shelf, magic, downloads, alert
    var title: String {
        switch self {
        case .ai: "Yapay zekâ"; case .clip: "Pano"; case .ask: L("Sor", "Ask"); case .folder: L("Klasör", "Folder")
        case .tools: L("Araçlar", "Tools"); case .templates: L("Şablonlar", "Templates"); case .cpu: "CPU %"; case .ram: "RAM %"
        case .music: L("Müzik (çalarken)", "Music (while playing)"); case .calendar: L("Takvim: sıradaki toplantı", "Calendar: next meeting"); case .timer: L("Pomodoro (çalışırken)", "Pomodoro (while running)")
        case .shelf: L("Dosya rafı", "File shelf"); case .magic: L("Sihirli araç", "Magic tool"); case .downloads: "Son indirilenler"; case .alert: L("Kaynak uyarısı", "Resource alert")
        }
    }
    var isStat: Bool { self == .cpu || self == .ram }
    var isModule: Bool { [.music, .calendar, .timer, .downloads, .alert].contains(self) }
    /// İzin gerektirenler varsayılan kapalı: kullanıcı açınca izin istenir.
    var defaultOn: Bool { self != .calendar }
    var module: Module? {
        switch self { case .music: .music; case .calendar: .calendar; case .timer: .timer; case .shelf: .shelf; case .downloads: .downloads; default: nil }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var hovering = false { didSet { if hovering && !oldValue && statsCount > 0 { stats.sample() } } }
    @Published var shown: [String: Bool] = Dictionary(uniqueKeysWithValues: Slot.allCases.map {
        ($0.rawValue, (UserDefaults.standard.object(forKey: "island.show." + $0.rawValue) as? Bool) ?? $0.defaultOn) })
    func shows(_ s: Slot) -> Bool { shown[s.rawValue] ?? s.defaultOn }
    func slotBinding(_ s: Slot) -> Binding<Bool> {
        Binding(get: { self.shows(s) }, set: {
            self.shown[s.rawValue] = $0; UserDefaults.standard.set($0, forKey: "island.show." + s.rawValue); self.slotChanged(s)
        })
    }
    /// Görünen ikon sayısı (istatistikler hariç; müzik/indirilenler dahil) ve istatistik sayısı.
    var iconCount: Int { Slot.allCases.filter { !$0.isStat && !$0.isModule && shows($0) }.count + extras.count }
    var statsCount: Int { Slot.allCases.filter { $0.isStat && shows($0) }.count }
    /// Yalnızca üzerine gelince görünen öğeler (kapalı halde yer kaplamaz).
    static let hoverOnly: Set<Slot> = [.templates, .folder, .cpu, .ram]
    /// Kapalı halde görünen ikonlar, soldan sağa (menü çubuğu çakışmasında sondan kırpılır).
    var closedKeys: [String] {
        var k = [String]()
        for (sl, id) in [(Slot.ai, "ai"), (.clip, "clip"), (.ask, "ask"), (.tools, "tools"), (.shelf, "shelf"), (.magic, "magic")] where shows(sl) { k.append(id) }
        return k + extras.map { "mod:\($0.rawValue)" }
    }
    /// Öndeki uygulamanın menüsü adaya değiyorsa kapalı halde en çok kaç ikon sığar (nil = sınır yok).
    @Published var closedLimit: Int? = nil
    /// Çentiksiz ekranda kapalı ada menüye / durum simgelerine değecekse: ekranın en üstünde 3 pt'lik ince çizgi (hover'da tam açılır).
    @Published var closedThin = false
    func showClosed(_ id: String) -> Bool { guard let l = closedLimit else { return true }; return (closedKeys.firstIndex(of: id) ?? 0) < l }
    var closedIconCount: Int { min(closedKeys.count, closedLimit ?? .max) }
    var closedStatsCount: Int { 0 }
    func geoSize(_ m: Mode, notch: CGSize, clip: Bool = false) -> CGSize {
        let big = m == .expanded
        let sz = Geo.size(m, notch: notch, count: big ? iconCount : closedIconCount, stats: big ? statsCount : closedStatsCount, clip: clip)
        return (closedThin && !big) ? CGSize(width: sz.width, height: 3) : sz
    }
    @Published var notifying = false
    @Published var clipOpen = false
    var onAsk: (() -> Void)?
    var askCtl: AskController?
    let clip = ClipStore()
    lazy var accel = AccelStore(clip: clip)
    let shortcuts = ShortcutStore()
    enum PanelKind { case ask, clip, shortcuts, tools, templates, music, calendar, timer, shelf, magic, downloads, procs }
    @Published var panelKind: PanelKind = .clip
    /// Pano / kısayol paneli aynı yerde açılır; aynı ikona tekrar basılırsa kapanır.
    func togglePanel(_ k: PanelKind) {
        // Aynı ikona tekrar basmak paneli kapatmaz (kullanıcı "çalışmadı" sanıyordu); kapatma: dışarı tıkla ya da Esc.
        panelKind = k; clipOpen = true
    }
    /// Aktif modüller (sonraki görevler bunu besler).
    @Published var active: Set<Module> = []
    @Published var pinned = (UserDefaults.standard.object(forKey: "pinned") as? Bool) ?? false {
        didSet { UserDefaults.standard.set(pinned, forKey: "pinned") }
    }
    @Published var theme: Theme = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .aurora {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
    }

    @Published var shotTarget: AI = Prefs.target {
        didSet { Prefs.target = shotTarget; shotOpen = Prefs.openMode(shotTarget) }
    }
    @Published var shotOpen: String = Prefs.openMode(Prefs.target) {
        didSet { Prefs.setOpenMode(shotTarget, shotOpen) }
    }

    private var clipFlashTask: Task<Void, Never>?
    /// Yeni kopya gelince pano ikonu kısa süre aktif görünür.
    func clipFlash() {
        active.insert(.clipboard)
        clipFlashTask?.cancel()
        clipFlashTask = Task { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { self.active.remove(.clipboard) } }
    }

    // Yapay zekâ yuvası: açık olan (birden fazlaysa en son etkin) uygulamanın logosu.
    @Published var aiApp: NSRunningApplication?
    private var aiLast: [pid_t: Date] = [:]
    func refreshAI() {
        let run = NSWorkspace.shared.runningApplications.filter { AIApps.matches($0) }
        aiApp = run.max { (aiLast[$0.processIdentifier] ?? .distantPast) < (aiLast[$1.processIdentifier] ?? .distantPast) }
        if aiApp != nil { active.insert(.claude) } else { active.remove(.claude) }
    }
    func aiActivated(_ a: NSRunningApplication) { if AIApps.matches(a) { aiLast[a.processIdentifier] = Date() }; refreshAI() }
    func openAI() {
        if let a = aiApp { a.activate(options: [.activateAllWindows]) }
        else if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") { NSWorkspace.shared.openApplication(at: u, configuration: .init()) }
        else { toast(L("Yapay zekâ uygulaması bulunamadı", "No AI app found")) }
    }

    // Araç bildirimleri (Claude Code vb.)
    @Published var requests: [AIRequest] = []
    private var starts: [String: Date] = [:]
    func handle(_ m: BridgeMsg) {
        let key = m.tool + m.session
        switch m.event {
        case "start": starts[key] = Date()
        case "done", "done-long":   // done-long: deneme (animasyon + ses)
            let long = m.event == "done-long" || (starts[key].map { Date().timeIntervalSince($0) >= 30 } ?? false)
            starts[key] = nil
            toast(L("\(Self.label(m)): iş bitti", "\(Self.label(m)): done"))
            if long { notify(); playSound("Glass") }
        case "waiting": toast(L("\(Self.label(m)) seni bekliyor", "\(Self.label(m)) is waiting for you")); notify(); playSound("Tink")
        default: toast(m.message.isEmpty ? Self.label(m) : "\(Self.label(m)): \(m.message)")
        }
    }
    /// "Araç · proje/sohbet adı" (ad tek satıra sığacak kadar kısaltılır).
    static func label(_ m: BridgeMsg) -> String {
        var n = m.name.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        if n.count > 28 { n = String(n.prefix(27)) + "…" }
        return n.isEmpty ? m.tool : "\(m.tool) · \(n)"
    }
    func addRequest(_ m: BridgeMsg, _ box: DecisionBox) {
        clipOpen = false
        Log.w("izin isteği: \(m.tool) \(m.title) \(m.message)"); requests.append(AIRequest(tool: m.tool, title: m.title, detail: m.message, name: m.name.count > 20 ? String(m.name.prefix(19)) + "…" : m.name, box: box))
        notify(); playSound("Tink")
    }
    func answer(_ r: AIRequest, allow: Bool) {   // yalnızca kullanıcı tıklamasıyla
        r.box.set(allow ? "allow" : "deny")
        requests.removeAll { $0.id == r.id }
        toast(allow ? L("İzin verildi", "Allowed") : L("Reddedildi", "Denied"))
    }
    func dropRequest(_ box: DecisionBox) { Log.w("izin isteği iptal (istemci kapandı)"); requests.removeAll { $0.box === box } }

    @Published var toastText: String?
    private var toastTask: Task<Void, Never>?
    /// Adanın altında 2 sn kısa onay bildirimi.
    func toast(_ s: String) {
        toastText = s
        toastTask?.cancel()
        toastTask = Task { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { self.toastText = nil } }
    }

    func playSound(_ fallback: String) {
        let d = UserDefaults.standard
        guard (d.object(forKey: "notify.sound") as? Bool) ?? true else { return }
        NSSound(named: d.string(forKey: "notify.soundName") ?? fallback)?.play()
    }

    @Published var infoHover = false
    var stripFrame: CGRect = .zero, gearFrame: CGRect = .zero
    /// Ada şeridindeki her tıklanabilir öğenin pencere içi çerçevesi (sol üst köşe başlangıçlı).
    var hitMap: [String: CGRect] = [:]
    func tap(_ id: String) {
        Log.w("tık: \(id)")
        switch id {
        case "Yapay zekâ": openAI()
        case "Pano": togglePanel(.clip)
        case "Sor": onAsk?()
        case "Klasör": togglePanel(.shortcuts)
        case "Araçlar": togglePanel(.tools)
        case "Şablonlar": togglePanel(.templates)
        case "Raf": togglePanel(.shelf)
        case "Sihirli araç": togglePanel(.magic)
        case "Kaynak": togglePanel(.procs)
        case "Ayarlar": NotificationCenter.default.post(name: .adaOpenSettings, object: nil)
        case "Bilgi": NotificationCenter.default.post(name: .adaOpenHelp, object: nil)
        default:
            if id.hasPrefix("mod:"), let m = Module(rawValue: String(id.dropFirst(4))) { openModule(m) }
        }
    }
    var infoFrame: CGRect = .zero   // bilgi ikonunun pencere içi gerçek çerçevesi (AdaView ölçer)
    var animType: String { UserDefaults.standard.string(forKey: "notify.animType") ?? "grow" }
    func notify(force: Bool = false) {
        guard force || ((UserDefaults.standard.object(forKey: "notify.anim") as? Bool) ?? true) else { return }
        notifying = true
        Task { try? await Task.sleep(for: .seconds(3)); self.notifying = false }
    }

    var mode: Mode { (hovering || pinned || clipOpen) ? .expanded : ((notifying && animType == "grow") ? .notify : (closedThin || closedIconCount + closedStatsCount == 0 ? .line : .icons)) }
    /// Yalnızca aktifken görünen ikonlar (müzik, indirilenler).
    var extras: [Module] {
        [.music, .calendar, .timer, .downloads].filter { m in active.contains(m) && Slot.allCases.first(where: { $0.module == m }).map(shows) ?? true }
    }
    func openModule(_ m: Module) {
        switch m {
        case .music: togglePanel(.music); case .calendar: togglePanel(.calendar); case .timer: togglePanel(.timer)
        case .shelf: togglePanel(.shelf); case .downloads: togglePanel(.downloads)
        case .claude: openAI(); case .clipboard: togglePanel(.clip)
        }
    }

    // MARK: Görev 9 modülleri
    let music = MusicStore()
    let calendar = CalendarStore()
    let pomodoro = PomodoroStore()
    let shelf = ShelfStore()
    let magic = MagicStore()
    let downloads = DownloadsStore()
    let procs = ProcStore()
    lazy var watch = ResourceWatch(stats: stats)
    @Published var hogAlert: HogAlert?
    @Published var alertCPU: Int = { let v = UserDefaults.standard.integer(forKey: "alert.cpu"); return v > 0 ? v : 30 }() {
        didSet { UserDefaults.standard.set(alertCPU, forKey: "alert.cpu") }
    }
    @Published var alertRAM: Int = { let v = UserDefaults.standard.integer(forKey: "alert.ram"); return v > 0 ? v : 25 }() {
        didSet { UserDefaults.standard.set(alertRAM, forKey: "alert.ram") }
    }

    private func setActive(_ m: Module, _ on: Bool) { if on { active.insert(m) } else { active.remove(m) } }

    func startModules() {
        music.onVisible = { [weak self] in self?.setActive(.music, $0) }
        music.onToast = { [weak self] in self?.toast($0) }
        music.start()
        calendar.onActive = { [weak self] in self?.setActive(.calendar, $0) }
        calendar.onToast = { [weak self] in self?.toast($0) }
        if shows(.calendar) { calendar.enable(prompt: false) }
        pomodoro.watched = { [weak self] in (self?.hovering ?? false) || (self?.clipOpen ?? false) }
        pomodoro.onActive = { [weak self] in self?.setActive(.timer, $0) }
        pomodoro.onFinish = { [weak self] p in
            guard let s = self else { return }
            s.toast(p == .work ? L("Pomodoro bitti, mola başladı", "Pomodoro finished, break started") : "Mola bitti")
            s.notify(); s.playSound("Glass")
        }
        shelf.onToast = { [weak self] in self?.toast($0) }
        magic.clip = clip; magic.shelf = shelf
        magic.onToast = { [weak self] in self?.toast($0) }
        magic.onNotify = { [weak self] in self?.notify(); self?.playSound("Glass") }
        downloads.onActive = { [weak self] in self?.setActive(.downloads, $0) }
        if shows(.downloads) { downloads.start() }
        watch.enabled = { [weak self] in self?.shows(.alert) ?? false }
        watch.cpuTh = { [weak self] in self?.alertCPU ?? 30 }
        watch.ramTh = { [weak self] in self?.alertRAM ?? 25 }
        watch.showing = { [weak self] in self?.hogAlert != nil }
        watch.onShow = { [weak self] in self?.showHog($0) }
        watch.start()
        NotificationCenter.default.addObserver(forName: .adaStartPomodoro, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let s = self else { return }
                guard s.shows(.timer) else { s.toast(L("Pomodoro ayarlardan kapalı", "Pomodoro is turned off in Settings")); return }
                if s.pomodoro.phase == .idle { s.pomodoro.startWork() }
                s.panelKind = .timer; s.clipOpen = true
            }
        }
    }

    func slotChanged(_ s: Slot) {
        switch s {
        case .cpu, .ram: if statsCount > 0 { stats.sample() }
        case .calendar: if shows(.calendar) { calendar.enable(prompt: true) } else { calendar.disable() }
        case .downloads: if shows(.downloads) { downloads.start() } else { downloads.stop() }
        default: break
        }
    }

    func showHog(_ a: HogAlert) {
        Log.w("kaynak uyarısı: \(a.text) (\(a.detail))")
        hogAlert = a; notify(); playSound("Tink")
        Task { try? await Task.sleep(for: .seconds(7)); if self.hogAlert?.id == a.id { self.hogAlert = nil; self.watch.hidden(a.key) } }
    }
    func ackHog(_ a: HogAlert) { watch.silence(a.key); hogAlert = nil; toast(L("Tamam, bu oturumda söylemem", "OK, I won't mention it this session")) }

    let stats = SysStats()
    private var statsTask: Task<Void, Never>?
    /// 5 sn'de bir; ada açıkken (fare üstünde / pano açık) 2 sn.
    func startStats() {
        stats.sample()
        statsTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds((self.hovering || self.clipOpen) ? 2 : 5))
                if self.statsCount > 0 { self.stats.sample() }   // CPU/RAM kapalıysa ölçüm yok
            }
        }
    }
    enum Mode { case line, icons, notify, expanded }
}
