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
                Text(L("Sor", "Ask")).font(.system(size: 12, weight: .semibold))
                if let it = m.item { Text(L("· \(it.kind == .image ? "görsel" : it.kind == .link ? "link" : "metin") ekli", "· \(it.kind == .image ? "image" : it.kind == .link ? "link" : "text") attached")).font(.system(size: 11)).foregroundStyle(.secondary) }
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
                    Text(L("Sorunu yaz veya dikte et", "Type or dictate your question")).font(.system(size: 12))
                        .foregroundStyle(.secondary).padding(9).allowsHitTesting(false)
                }
            }.frame(height: 80)
            HStack(spacing: 8) {
                Button { dict.toggle(base: m.text) { m.text = $0 } } label: {
                    Image(systemName: dict.listening ? "mic.fill" : "mic").foregroundStyle(dict.listening ? .red : .primary)
                }.help(L("Sesli dikte (cihaz üstü)", "Voice dictation (on-device)"))
                Menu {
                    ForEach(clip.templates.filter { $0.cat == "prompt" }) { t in
                        Button(t.title) { m.text = t.body }
                    }
                } label: { Label(L("Şablon", "Template"), systemImage: "sparkles") }.menuStyle(.borderlessButton).fixedSize()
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
            Text(dict.error ?? (m.status.isEmpty ? L("Hedefi seç: \(m.item == nil ? "soru" : "öğe ve soru") yapıştırılır, göndermek sana kalır (⌘↩ = \(Prefs.target.name))", "Pick a target: the \(m.item == nil ? "question" : "item and question") is pasted, sending is up to you (⌘↩ = \(Prefs.target.name))") : m.status))
                .font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12).frame(maxWidth: 460)
        .environment(\.colorScheme, .dark)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { focus = true } }
        .onDisappear { dict.stop() }
    }
}

@MainActor
final class AskController {
    let clip: ClipStore
    var onDone: ((String) -> Void)?
    private var model: AskModel?

    init(clip: ClipStore) {
        self.clip = clip
        AskHub.open = { [weak self] it in NotificationCenter.default.post(name: .adaCloseClip, object: nil); self?.show(item: it) }
    }

    /// Sor artık adanın kendi panel alanında açılır (ayrı pencere yok). true: göster, false: gizle.
    var present: ((Bool) -> Void)?
    private(set) var current: AskModel?

    func toggle() { current == nil ? show() : close() }
    /// Açıksa aynı soruyla kalır (yazılanı kaybetmez), değilse açar.
    func showOrFocus() { if current != nil { present?(true) } else { show() } }

    func show(item: ClipItem? = nil) {
        let m = AskModel(item: item); model = m; current = m
        present?(true)
        Log.w("Sor: adanın içinde açıldı")
    }

    func close() { current = nil; model = nil; present?(false) }
    func sendFromView(_ ai: AI) { Task { await send(ai) } }

    func debugSend(_ ai: AI, _ t: String) { show(); model?.text = t; Task { await send(ai) } }

    private func send(_ ai: AI) async {
        guard let m = model else { return }
        let text = m.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || m.item != nil else { m.status = L("Önce soruyu yaz", "Write your question first"); return }
        m.busy = true; m.status = L("\(ai.name) açılıyor…", "Opening \(ai.name)…"); Log.w("ask send \(ai.name) item=\(m.item?.kind.rawValue ?? "-") len=\(text.count)")
        present?(false)   // hedef uygulama öne gelirken ada paneli kapanır
        var img: String?, body = text
        if let it = m.item {
            if it.kind == .image { img = it.imagePath } else { body = text + "\n\n" + it.text }
        }
        let err = await Delivery.deliver(ai: ai, imagePath: img, text: body, clip: clip)
        Log.w("ask sonuç: \(err ?? "ok")")
        if let err {
            m.busy = false; m.status = err; onDone?(err)
            present?(true)
            return
        }
        if let it = m.item, it.kind == .image, let p = it.imagePath, let d = try? Data(contentsOf: URL(fileURLWithPath: p)) {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setData(d, forType: .png); clip.syncChangeCount()
        }
        close(); onDone?(L("Yapıştırıldı: \(ai.name)", "Pasted: \(ai.name)"))
    }
}
