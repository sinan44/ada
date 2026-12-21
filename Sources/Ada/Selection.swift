import AppKit
import SwiftUI

// MARK: - Seçili metin menüsü (çift sağ Cmd): Claude'a sor · Çevir · Düzelt · Özetle

enum SelAction: CaseIterable {
    case ask, translate, fix, summarize
    var title: String { (Lang.isTR ? ["Claude'a sor", L("Çevir", "Translate"), L("Düzelt", "Fix"), L("Özetle", "Summarize")] : ["Ask Claude", "Translate", "Fix", "Summarize"])[SelAction.allCases.firstIndex(of: self)!] }
    var icon: String { ["questionmark.bubble", "character.bubble", "checkmark.circle", "text.alignleft"][SelAction.allCases.firstIndex(of: self)!] }
    /// Özetle her zaman Gemini; Claude'a sor her zaman Claude; diğerleri seçili varsayılan yapay zekâ.
    var target: AI { self == .summarize ? .gemini : self == .ask ? .claude : Prefs.target }
    /// Hazır prompt, seçili dilde yazılır ve cevap da o dilde istenir.
    var prompt: String {
        if Lang.isTR {
            switch self {
            case .ask: return L("Şu metin hakkında yardımcı ol (Türkçe cevap ver):", "Help me with the following text (answer in English):")
            case .translate: return L("Aşağıdaki metni Türkçeye çevir (zaten Türkçeyse İngilizceye). Sadece çeviriyi yaz:", "Translate the following text into English (into Turkish if it is already English). Write only the translation:")
            case .fix: return L("Aşağıdaki metnin yazım ve dil bilgisi hatalarını düzelt, anlamı ve tonu koru. Sadece düzeltilmiş metni yaz:", "Fix the spelling and grammar of the following text, keeping the meaning and tone. Write only the corrected text:")
            case .summarize: return L("Aşağıdaki metni Türkçe olarak kısa ve net özetle:", "Summarize the following text briefly and clearly in English:")
            }
        }
        switch self {
        case .ask: return "Help me with the following text (reply in English):"
        case .translate: return "Translate the following text into English (into Turkish if it is already English). Write only the translation:"
        case .fix: return "Fix the spelling and grammar of the following text, keeping its meaning and tone. Write only the corrected text:"
        case .summarize: return "Summarize the following text briefly and clearly, in English:"
        }
    }
}

struct SelView: View {
    let text: String
    let onPick: (SelAction) -> Void
    let onClose: () -> Void
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L("Seçili metin", "Selected text")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Text(text.prefix(160) + (text.count > 160 ? "…" : "")).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
            HStack(spacing: 6) {
                ForEach(SelAction.allCases, id: \.self) { a in
                    Button { onPick(a) } label: { Label(a.title, systemImage: a.icon).font(.system(size: 11)).frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).tint(.gray.opacity(0.5))
                        .help(L("\(a.target.name)'a yapıştırır; göndermek sana kalır", "Pastes into \(a.target.name); sending is up to you"))
                }
            }
        }
        .padding(12).frame(width: 420)
        .background(Color.black.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, .dark)
    }
}

@MainActor
final class SelectionController {
    let clip: ClipStore
    var onDone: ((String) -> Void)?
    private var panel: ShotPanel?
    private var busy = false
    init(clip: ClipStore) { self.clip = clip }

    func begin() {
        guard !busy else { return }
        guard AXIsProcessTrusted() else {
            onDone?(L("Erişilebilirlik izni yok: Ayarlar'da Ada'yı aç", "No Accessibility permission: enable Ada in Settings")); Log.w("sel: AX yok"); return
        }
        close(); busy = true
        Task {
            let t = await Self.selectedText(clip: clip)
            busy = false
            Log.w("sel: \(t?.count ?? 0) karakter")
            guard let t, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { onDone?(L("Seçili metin yok", "No text selected")); return }
            show(t)
        }
    }

    /// Önce Erişilebilirlik (kAXSelectedText); olmazsa ⌘C ile oku ve panoyu eski haline getir.
    static func selectedText(clip: ClipStore) async -> String? {
        let sys = AXUIElementCreateSystemWide()
        var f: CFTypeRef?
        if AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &f) == .success, let f,
           CFGetTypeID(f) == AXUIElementGetTypeID() {
            var v: CFTypeRef?
            if AXUIElementCopyAttributeValue(f as! AXUIElement, kAXSelectedTextAttribute as CFString, &v) == .success,
               let s = v as? String, !s.isEmpty { return s }
        }
        let pb = NSPasteboard.general
        let saved: [[(NSPasteboard.PasteboardType, Data)]] = (pb.pasteboardItems ?? []).map { it in
            it.types.compactMap { t in it.data(forType: t).map { (t, $0) } }
        }
        let before = pb.changeCount
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: down)   // C
            e?.flags = .maskCommand; e?.post(tap: .cghidEventTap)
        }
        var out: String?
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(50))
            if pb.changeCount != before { out = pb.string(forType: .string); break }
        }
        if pb.changeCount != before {
            pb.clearContents()
            for item in saved {
                let n = NSPasteboardItem()
                for (t, d) in item { n.setData(d, forType: t) }
                pb.writeObjects([n])
            }
        }
        clip.syncChangeCount()
        return out
    }

    private func show(_ text: String) {
        let host = NSHostingView(rootView: SelView(text: text,
            onPick: { [weak self] a in self?.run(a, text) }, onClose: { [weak self] in self?.close() }))
        let size = host.fittingSize
        let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens[0]
        let p = ShotPanel(contentRect: NSRect(x: s.frame.midX - size.width / 2, y: s.frame.maxY - size.height - s.safeAreaInsets.top - 50,
                                              width: size.width, height: size.height),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)   // adanın (statusBar) üstünde
        p.contentView = host
        p.onEsc = { [weak self] in self?.close() }
        panel = p
        p.orderFrontRegardless(); p.makeKey()
    }

    func close() { panel?.orderOut(nil); panel?.contentView = nil; panel = nil }

    func debugPick(_ a: SelAction, _ t: String) { run(a, t) }

    private func run(_ a: SelAction, _ text: String) {
        close()
        Log.w("sel eylem \(a.title) → \(a.target.name)")
        Task {
            let err = await Delivery.deliver(ai: a.target, imagePath: nil, text: a.prompt + "\n\n" + text, clip: clip)
            Log.w("sel sonuç: \(err ?? "ok")")
            onDone?(err ?? L("Yapıştırıldı: \(a.target.name)", "Pasted: \(a.target.name)"))
        }
    }
}
