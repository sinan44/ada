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

@MainActor
final class AppState: ObservableObject {
    @Published var hovering = false
    @Published var notifying = false
    @Published var clipOpen = false
    @Published var tip: String?
    var tipFrames: [String: CGRect] = [:]
    var onAsk: (() -> Void)?
    let clip = ClipStore()
    /// Aktif modüller (sonraki görevler bunu besler).
    @Published var active: Set<Module> = []
    @Published var pinned = (UserDefaults.standard.object(forKey: "pinned") as? Bool) ?? true {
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

    @Published var toastText: String?
    private var toastTask: Task<Void, Never>?
    /// Adanın altında 2 sn kısa onay bildirimi.
    func toast(_ s: String) {
        toastText = s
        toastTask?.cancel()
        toastTask = Task { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { self.toastText = nil } }
    }

    func notify() {
        notifying = true
        Task { try? await Task.sleep(for: .seconds(3)); self.notifying = false }
    }

    var mode: Mode { (hovering || pinned || clipOpen) ? .expanded : (notifying ? .notify : .icons) }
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
