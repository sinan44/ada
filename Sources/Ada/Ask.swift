import AppKit
import SwiftUI

// MARK: - Sor alanı: soru yaz / dikte et → Claude · ChatGPT · Gemini seç → yapıştır (gönderme yok)

@MainActor
final class AskModel: ObservableObject {
    @Published var text = ""
    @Published var status = ""
    @Published var busy = false
    let item: ClipItem?
    init(item: ClipItem? = nil) { self.item = item }
}

/// Pano satırındaki "Sor" düğmesi buradan Sor panelini açar.
@MainActor
enum AskHub { static var open: ((ClipItem) -> Void)? }

struct AskView: View {
    @ObservedObject var m: AskModel
    @ObservedObject var clip: ClipStore
    @StateObject private var dict = Dictation()
    @FocusState private var focus: Bool
    let onSend: (AI) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Sor").font(.system(size: 12, weight: .semibold))
                if let it = m.item { Text("· \(it.kind == .image ? "görsel" : it.kind == .link ? "link" : "metin") ekli").font(.system(size: 11)).foregroundStyle(.secondary) }
                Spacer()
                Button { dict.stop(); onClose() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            if let it = m.item {
                if it.kind == .image, let p = it.imagePath, let img = Thumb.image(p) {
                    Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 90).clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    Text(it.text.prefix(200)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: $m.text).font(.system(size: 12)).scrollContentBackground(.hidden)
                    .focused($focus)
                    .padding(4).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                if m.text.isEmpty {
                    Text("Sorunu yaz veya dikte et").font(.system(size: 12))
                        .foregroundStyle(.secondary).padding(9).allowsHitTesting(false)
                }
            }.frame(height: 80)
            HStack(spacing: 8) {
                Button { dict.toggle(base: m.text) { m.text = $0 } } label: {
                    Image(systemName: dict.listening ? "mic.fill" : "mic").foregroundStyle(dict.listening ? .red : .primary)
                }.help("Sesli dikte (cihaz üstü)")
                Menu {
                    ForEach(clip.templates.filter { $0.cat == "prompt" }) { t in
                        Button(t.title) { m.text = t.body }
                    }
                } label: { Label("Şablon", systemImage: "sparkles") }.menuStyle(.borderlessButton).fixedSize()
                Spacer()
            }
            HStack(spacing: 6) {
                ForEach(AI.allCases, id: \.self) { ai in
                    let isDefault = ai == Prefs.target
                    let b = Button { dict.stop(); onSend(ai) } label: { Text(ai.name).frame(maxWidth: .infinity) }
                    Group { if isDefault { b.keyboardShortcut(.return, modifiers: .command) } else { b } }
                        .buttonStyle(.borderedProminent)
                        .tint(isDefault ? .accentColor : .gray.opacity(0.5))
                        .disabled(m.busy || (m.item == nil && m.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                }
            }
            Text(dict.error ?? (m.status.isEmpty ? "Hedefi seç: \(m.item == nil ? "soru" : "öğe ve soru") yapıştırılır, göndermek sana kalır (⌘↩ = \(Prefs.target.name))" : m.status))
                .font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12).frame(width: 400)
        .background(Color.black.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, .dark)
        .onAppear { focus = true }
    }
}

@MainActor
final class AskController {
    let clip: ClipStore
    var onDone: ((String) -> Void)?
    private var panel: ShotPanel?
    private var model: AskModel?

    init(clip: ClipStore) {
        self.clip = clip
        AskHub.open = { [weak self] it in NotificationCenter.default.post(name: .adaCloseClip, object: nil); self?.show(item: it) }
    }

    func toggle() { panel == nil ? show() : close() }
    /// Açıksa öne getirir (yazılanı kaybetmez), değilse açar.
    func showOrFocus() { if let p = panel { p.makeKeyAndOrderFront(nil) } else { show() } }

    func show(item: ClipItem? = nil) {
        close()
        let m = AskModel(item: item); model = m
        let view = AskView(m: m, clip: clip,
                           onSend: { [weak self] ai in Task { await self?.send(ai) } },
                           onClose: { [weak self] in self?.close() })
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens[0]
        let p = ShotPanel(contentRect: NSRect(x: s.frame.midX - size.width / 2, y: s.frame.maxY - size.height - s.safeAreaInsets.top - 46 - 10,   // adanın alt kenarının hemen altı
                                              width: size.width, height: size.height),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)   // adanın (statusBar) üstünde
        p.contentView = host
        p.onEsc = { [weak self] in self?.close() }
        panel = p
        NotificationCenter.default.post(name: .adaCloseClip, object: nil)   // açık ada paneli Sor'u örtmesin
        Log.w("Sor paneli: \(p.frame) seviye=\(p.level.rawValue)")
        p.orderFrontRegardless(); p.makeKey()
    }

    func close() {
        panel?.orderOut(nil); panel?.contentView = nil; panel = nil; model = nil
    }

    func debugSend(_ ai: AI, _ t: String) { show(); model?.text = t; Task { await send(ai) } }

    private func send(_ ai: AI) async {
        guard let m = model else { return }
        let text = m.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || m.item != nil else { m.status = "Önce soruyu yaz"; return }
        m.busy = true; m.status = "\(ai.name) açılıyor…"; Log.w("ask send \(ai.name) item=\(m.item?.kind.rawValue ?? "-") len=\(text.count)")
        panel?.orderOut(nil)
        var img: String?, body = text
        if let it = m.item {
            if it.kind == .image { img = it.imagePath } else { body = text + "\n\n" + it.text }
        }
        let err = await Delivery.deliver(ai: ai, imagePath: img, text: body, clip: clip)
        Log.w("ask sonuç: \(err ?? "ok")")
        if let err {
            m.busy = false; m.status = err; onDone?(err)
            panel?.orderFrontRegardless(); panel?.makeKey()
            return
        }
        if let it = m.item, it.kind == .image, let p = it.imagePath, let d = try? Data(contentsOf: URL(fileURLWithPath: p)) {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setData(d, forType: .png); clip.syncChangeCount()
        }
        close(); onDone?("Yapıştırıldı: \(ai.name)")
    }
}
