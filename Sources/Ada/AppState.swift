import SwiftUI

import AppKit

extension Module {
    /// Kurulu uygulamanın gerçek ikonu (çalışma anında); yoksa nil → SF Symbol.
    @MainActor static var iconCache: [Module: NSImage] = [:]
    @MainActor var appIcon: NSImage? {
        if let c = Module.iconCache[self] { return c }
        let ws = NSWorkspace.shared
        var path: String?
        switch self {
        case .claude: path = ws.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")?.path
        case .music: path = ws.urlForApplication(withBundleIdentifier: "com.apple.Music")?.path
        case .downloads: path = NSHomeDirectory() + "/Downloads"
        case .clipboard: path = nil
        }
        guard let p = path, FileManager.default.fileExists(atPath: p) else { return nil }
        let img = ws.icon(forFile: p); img.size = NSSize(width: 24, height: 24)
        Module.iconCache[self] = img
        return img
    }
}

enum Module: String, CaseIterable {
    case claude, music, clipboard, downloads
    var symbol: String {
        switch self {
        case .claude: "sparkle"
        case .music: "music.note"
        case .clipboard: "doc.on.clipboard"
        case .downloads: "arrow.down.circle"
        }
    }
    var label: String {
        switch self {
        case .claude: "Claude"
        case .music: "Müzik"
        case .clipboard: "Pano"
        case .downloads: "İndirilenler"
        }
    }
}

/// Adanın altında bekleyen izin isteği (İzin ver / Reddet).
struct AIRequest: Identifiable {
    let id = UUID()
    let tool: String, title: String, detail: String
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
    var title: String {
        switch self {
        case .ai: "Yapay zekâ"; case .clip: "Pano"; case .ask: "Sor"; case .folder: "Klasör"
        case .tools: "Araçlar"; case .templates: "Şablonlar"; case .cpu: "CPU %"; case .ram: "RAM %"
        }
    }
    var isStat: Bool { self == .cpu || self == .ram }
}

@MainActor
final class AppState: ObservableObject {
    @Published var hovering = false
    @Published var shown: [String: Bool] = Dictionary(uniqueKeysWithValues: Slot.allCases.map {
        ($0.rawValue, (UserDefaults.standard.object(forKey: "island.show." + $0.rawValue) as? Bool) ?? true) })
    func shows(_ s: Slot) -> Bool { shown[s.rawValue] ?? true }
    func slotBinding(_ s: Slot) -> Binding<Bool> {
        Binding(get: { self.shows(s) }, set: { self.shown[s.rawValue] = $0; UserDefaults.standard.set($0, forKey: "island.show." + s.rawValue) })
    }
    /// Görünen ikon sayısı (istatistikler hariç; müzik/indirilenler dahil) ve istatistik sayısı.
    var iconCount: Int { Slot.allCases.filter { !$0.isStat && shows($0) }.count + extras.count }
    var statsCount: Int { Slot.allCases.filter { $0.isStat && shows($0) }.count }
    @Published var notifying = false
    @Published var clipOpen = false
    var onAsk: (() -> Void)?
    let clip = ClipStore()
    lazy var accel = AccelStore(clip: clip)
    let shortcuts = ShortcutStore()
    enum PanelKind { case clip, shortcuts, tools, templates }
    @Published var panelKind: PanelKind = .clip
    /// Pano / kısayol paneli aynı yerde açılır; aynı ikona tekrar basılırsa kapanır.
    func togglePanel(_ k: PanelKind) {
        if clipOpen && panelKind == k { clipOpen = false } else { panelKind = k; clipOpen = true }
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
        else { toast("Yapay zekâ uygulaması bulunamadı") }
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
            toast("\(m.tool): iş bitti")
            if long { notify(); playSound("Glass") }
        case "waiting": toast("\(m.tool) seni bekliyor"); notify(); playSound("Tink")
        default: toast(m.message.isEmpty ? m.tool : "\(m.tool): \(m.message)")
        }
    }
    func addRequest(_ m: BridgeMsg, _ box: DecisionBox) {
        clipOpen = false
        Log.w("izin isteği: \(m.tool) \(m.title) \(m.message)"); requests.append(AIRequest(tool: m.tool, title: m.title, detail: m.message, box: box))
        notify(); playSound("Tink")
    }
    func answer(_ r: AIRequest, allow: Bool) {   // yalnızca kullanıcı tıklamasıyla
        r.box.set(allow ? "allow" : "deny")
        requests.removeAll { $0.id == r.id }
        toast(allow ? "İzin verildi" : "Reddedildi")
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

    func notify() {
        guard (UserDefaults.standard.object(forKey: "notify.anim") as? Bool) ?? true else { return }
        notifying = true
        Task { try? await Task.sleep(for: .seconds(3)); self.notifying = false }
    }

    var mode: Mode { (hovering || pinned || clipOpen) ? .expanded : (notifying ? .notify : (iconCount + statsCount == 0 ? .line : .icons)) }
    /// Yalnızca aktifken görünen ikonlar (müzik, indirilenler).
    var extras: [Module] { [.music, .downloads].filter { active.contains($0) } }

    let stats = SysStats()
    private var statsTask: Task<Void, Never>?
    /// 5 sn'de bir; ada açıkken (fare üstünde / pano açık) 2 sn.
    func startStats() {
        stats.sample()
        statsTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds((self.hovering || self.clipOpen) ? 2 : 5))
                self.stats.sample()
            }
        }
    }
    enum Mode { case line, icons, notify, expanded }
}
