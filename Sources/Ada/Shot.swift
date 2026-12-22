import AppKit
import SwiftUI
import Speech
import AVFoundation
import ImageIO

// MARK: - Hedefler ve ayarlar

enum AI: String, CaseIterable {
    case claude, chatgpt, gemini
    var name: String { ["claude": "Claude", "chatgpt": "ChatGPT", "gemini": "Gemini"][rawValue]! }
    var bundle: String { ["claude": "com.anthropic.claudefordesktop", "chatgpt": "com.openai.chat", "gemini": ""][rawValue]! }
    var url: URL { URL(string: ["claude": "https://claude.ai/new", "chatgpt": "https://chatgpt.com/", "gemini": "https://gemini.google.com/app"][rawValue]!)! }
    /// Varsayılan: tarayıcı (sistem varsayılanı); her biri için Ayarlar'dan masaüstü uygulaması seçilebilir.
    var defaultOpen: String { "web" }   // ilk kurulumda sistemin varsayılan tarayıcısı; Ayarlar'dan değişir
}

enum Prefs {
    static var target: AI {
        get { AI(rawValue: UserDefaults.standard.string(forKey: "shot.target") ?? "") ?? .claude }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "shot.target") }
    }
    static func openMode(_ a: AI) -> String { UserDefaults.standard.string(forKey: "open.\(a.rawValue)") ?? a.defaultOpen }
    static func setOpenMode(_ a: AI, _ m: String) { UserDefaults.standard.set(m, forKey: "open.\(a.rawValue)") }
}

// MARK: - Dikte (cihaz üstü)

@MainActor
final class Dictation: ObservableObject {
    @Published var listening = false { didSet { Dictation.anyListening = listening } }
    nonisolated(unsafe) static var anyListening = false
    @Published var error: String?
    private let engine = AVAudioEngine()
    private var req: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func toggle(base: String, update: @escaping (String) -> Void) {
        if listening { stop(); return }
        error = nil
        SFSpeechRecognizer.requestAuthorization { st in
            AVCaptureDevice.requestAccess(for: .audio) { ok in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard st == .authorized, ok else { self.error = L("Mikrofon / Konuşma tanıma izni gerekli", "Microphone / Speech Recognition permission needed"); return }
                        self.begin(base: base, update: update)
                    }
                }
            }
        }
    }

    private func begin(base: String, update: @escaping (String) -> Void) {
        guard let rec = SFSpeechRecognizer(locale: Locale.current), rec.isAvailable else { error = L("Bu dil için dikte yok", "Dictation is not available for this language"); return }
        guard rec.supportsOnDeviceRecognition else { error = L("Cihaz üstü dikte bu dilde kurulu değil (Sistem Ayarları › Klavye › Dikte)", "On-device dictation is not installed for this language (System Settings › Keyboard › Dictation)"); return }
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.requiresOnDeviceRecognition = true; r.shouldReportPartialResults = true
        req = r
        let inp = engine.inputNode
        inp.installTap(onBus: 0, bufferSize: 2048, format: inp.outputFormat(forBus: 0)) { buf, _ in r.append(buf) }
        engine.prepare()
        do { try engine.start() } catch { self.error = L("Mikrofon açılamadı", "Could not open the microphone"); stop(); return }
        listening = true
        let sep = base.isEmpty || base.hasSuffix(" ") || base.hasSuffix("\n") ? "" : " "
        task = rec.recognitionTask(with: r) { res, err in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let res { update(base + sep + res.bestTranscription.formattedString) }
                    if err != nil || res?.isFinal == true { self.stop() }
                }
            }
        }
    }

    func stop() {
        if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
        req?.endAudio(); task?.cancel(); req = nil; task = nil
        listening = false
    }
}

// MARK: - Ekran görüntüsü sonrası mini ada

final class ShotPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var onEsc: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onEsc?() }
}

@MainActor
final class MiniModel: ObservableObject {
    @Published var pulled = false
    @Published var busy = false
    let thumb: NSImage?
    init(path: String) {
        if let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
           let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 160] as CFDictionary) {
            thumb = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
        } else { thumb = nil }
    }
}

struct MiniView: View {
    @ObservedObject var m: MiniModel
    let theme: Theme
    let onAsk: () -> Void
    let onKeep: () -> Void
    let onOCR: () -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let t = m.thumb {
                Image(nsImage: t).resizable().scaledToFill().frame(width: 46, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            Button(action: onAsk) { Label(L("Sor", "Ask"), systemImage: "bubble.left.and.text.bubble.right") }
                .buttonStyle(.borderedProminent).controlSize(.small)
            Button(action: onKeep) { Label(L("Kalıcıya al", "Keep"), systemImage: "pin") }
                .buttonStyle(.bordered).controlSize(.small)
            Button(action: onOCR) { Image(systemName: "text.viewfinder") }
                .buttonStyle(.bordered).controlSize(.small).help(L("Yazıya çevir (panoya kopyalanır)", "Convert to text (copied to clipboard)")).disabled(m.busy)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.black.opacity(0.95))
        .overlay(alignment: .bottom) {
            LinearGradient(colors: theme.colors, startPoint: .leading, endPoint: .trailing).frame(height: 2)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, .dark)
        .padding(8)
        // Ana adanın içine çekilme: yukarı kayıp küçülerek kaybolur
        .scaleEffect(m.pulled ? 0.25 : 1, anchor: .top)
        .offset(y: m.pulled ? -30 : 0)
        .opacity(m.pulled ? 0 : 1)
        .animation(.easeIn(duration: 0.35), value: m.pulled)
        .onHover(perform: onHover)
    }
}

// MARK: - Denetleyici

@MainActor
final class ShotController {
    let clip: ClipStore
    var theme: () -> Theme = { .aurora }
    var onDone: ((String) -> Void)?
    private var panel: ShotPanel?
    private var model: MiniModel?
    private var path = ""
    private var hovering = false
    private var timerTask: Task<Void, Never>?
    private var capturing = false
    private var askedThisRun = false
    private let dir = NSHomeDirectory() + "/Library/Caches/Ada/shots"

    init(clip: ClipStore) { self.clip = clip }

    /// Çift Option → alan seç (sistemin screencapture aracı; ESC iptal).
    func begin() {
        guard !capturing else { return }
        if !CGPreflightScreenCaptureAccess() {
            let d = UserDefaults.standard
            if !d.bool(forKey: "screenAsked") { d.set(true, forKey: "screenAsked"); CGRequestScreenCaptureAccess() }
            else if !askedThisRun {
                askedThisRun = true
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
            return
        }
        closePanel()
        purgeOld()
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let path = dir + "/shot-\(Int(Date().timeIntervalSince1970)).png"
        capturing = true
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-s", "-x", path]
        p.terminationHandler = { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.capturing = false
                if FileManager.default.fileExists(atPath: path) { self.present(path) }
            } }
        }
        do { try p.run() } catch { capturing = false }
    }

    /// Shots klasöründe 1 saatten eski dosyaları sil (Sor akışı dosyayı gönderene kadar tutar).
    private func purgeOld() {
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] {
            let p = dir + "/" + f
            if let d = (try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date, Date().timeIntervalSince(d) > 3600 { try? fm.removeItem(atPath: p) }
        }
    }

    func present(_ path: String) {
        closePanel()
        self.path = path
        if let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
            let pb = NSPasteboard.general; pb.clearContents(); clip.nextImageSource = "Ekran görüntüsü"; pb.setData(data, forType: .png)   // "Bu oturum"a düşer
        }
        let m = MiniModel(path: path); model = m
        let view = MiniView(m: m, theme: theme(),
                            onAsk: { [weak self] in self?.ask() },
                            onKeep: { [weak self] in self?.keep() },
                            onOCR: { [weak self] in self?.ocr() },
                            onHover: { [weak self] h in self?.hovering = h })
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens[0]
        let p = ShotPanel(contentRect: NSRect(x: s.frame.midX - size.width / 2, y: s.frame.maxY - size.height - s.safeAreaInsets.top - 46,
                                              width: size.width, height: size.height),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)   // adanın (statusBar) üstünde
        p.contentView = host
        p.onEsc = { [weak self] in self?.closePanel() }
        panel = p
        p.orderFrontRegardless()
        // 3 sn dokunulmazsa çekilip kaybolur; fare üstündeyken süre durur.
        timerTask = Task { @MainActor in
            var t = 0.0
            while t < 3.0 {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
                if !self.hovering && !m.busy { t += 0.1 }
            }
            m.pulled = true
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self.closePanel() }
        }
    }

    private func closePanel() {
        timerTask?.cancel(); timerTask = nil; hovering = false
        panel?.orderOut(nil); panel?.contentView = nil; panel = nil; model = nil
    }

    /// Pano geçmişindeki (Bu oturum) ekran görüntüsü öğesi; henüz yakalanmadıysa kısa süre bekler.
    private func sessionItem() async -> ClipItem? {
        for _ in 0..<15 {
            if let it = clip.session.first(where: { $0.kind == .image && $0.source == "Ekran görüntüsü" }) { return it }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return nil
    }

    private func ask() {
        let p = path
        closePanel()
        Task {
            let it = await sessionItem() ?? ClipItem(kind: .image, imagePath: p, source: "Ekran görüntüsü")
            AskHub.open?(it)
        }
    }

    private func keep() {
        closePanel()
        Task {
            if let it = await sessionItem() { clip.persist(it) } else { onDone?(L("Kaydedilemedi", "Could not save")) }
        }
    }

    // Yazıya çevir: OCR (Apple Vision, yerel) → panoya + bildirim
    private func ocr() {
        let p = path
        closePanel()
        Task.detached {
            let t = ClipStore.recognize(path: p).trimmingCharacters(in: .whitespacesAndNewlines)
            await MainActor.run {
                if t.isEmpty { self.onDone?(L("Görselde yazı bulunamadı", "No text found in the image")); return }
                self.clip.copyText(t)
                self.onDone?(L("Yazı panoya kopyalandı", "Text copied to the clipboard"))
            }
        }
    }
}

// MARK: - Ortak gönderim (Ekran görüntüsü + Sor): hedefi öne getir, yapıştır; Enter'a basılmaz

enum Log {
    static func w(_ m: String) {
        let p = NSHomeDirectory() + "/Library/Caches/Ada/ada.log"
        let line = "\(Date()) \(m)\n"
        if let h = FileHandle(forWritingAtPath: p) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(toFile: p, atomically: true, encoding: .utf8) }
    }
}

enum Delivery {
    @MainActor static var opened = false
    /// Hata varsa metnini döner; başarıda nil.
    @MainActor
    static func deliver(ai: AI, imagePath: String?, text: String, clip: ClipStore) async -> String? {
        Log.w("deliver \(ai.name) AX=\(AXIsProcessTrusted())")
        guard AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) else {
            if !opened { opened = true; NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }
            return L("Erişilebilirlik izni yok: Ayarlar'da Ada'yı aç (varsa kapat-aç), sonra tekrar dene", "No Accessibility permission: enable Ada in Settings (toggle off/on if it is already on), then try again")
        }
        let ws = NSWorkspace.shared
        let useApp = Prefs.openMode(ai) == "app" && !ai.bundle.isEmpty && ws.urlForApplication(withBundleIdentifier: ai.bundle) != nil
        let browser = Prefs.browserID
        let want = useApp ? ai.bundle : browser
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
        if useApp, let u = ws.urlForApplication(withBundleIdentifier: ai.bundle) {
            _ = try? await ws.openApplication(at: u, configuration: cfg)
        } else if let c = ws.urlForApplication(withBundleIdentifier: browser) {
            _ = try? await ws.open([ai.url], withApplicationAt: c, configuration: cfg)
        } else { ws.open(ai.url) }
        var ok = false
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(200))
            if ws.frontmostApplication?.bundleIdentifier == want { ok = true; break }
        }
        Log.w("önde: \(ok) frontmost=\(ws.frontmostApplication?.bundleIdentifier ?? "-") want=\(want)")
        guard ok else { return L("\(ai.name) öne gelmedi; yapıştırılmadı", "\(ai.name) did not come to the front; nothing was pasted") }
        if useApp { try? await Task.sleep(for: .seconds(0.8)) }
        else {
            // Site yüklenip giriş kutusu odaklanana kadar bekle (en çok 15 sn); sayfa erişilebilirliği açılır.
            try? await Task.sleep(for: .seconds(1.5))
            let got = await waitForInput(pid: ws.frontmostApplication?.processIdentifier ?? 0)
            Log.w("giriş kutusu odakta: \(got)")
            if !got { try? await Task.sleep(for: .seconds(2)) }
            focusedInput = got
        }
        guard ws.frontmostApplication?.bundleIdentifier == want else { return L("Odak değişti; yapıştırılmadı", "Focus changed; nothing was pasted") }
        if let imagePath, let data = try? Data(contentsOf: URL(fileURLWithPath: imagePath)) {
            let pb = NSPasteboard.general; pb.clearContents(); pb.setData(data, forType: .png); clip.syncChangeCount()
            paste(); try? await Task.sleep(for: .seconds(1.2))
        }
        if !text.isEmpty, ws.frontmostApplication?.bundleIdentifier == want {
            let pb = NSPasteboard.general; pb.clearContents(); pb.setString(text, forType: .string); clip.syncChangeCount()
            paste(); try? await Task.sleep(for: .seconds(0.4))
        }
        if !useApp, !focusedInput {
            let pb = NSPasteboard.general; pb.clearContents(); pb.setString(text, forType: .string); clip.syncChangeCount()
            return L("Giriş kutusu bulunamadı: metin panoda, sayfaya tıklayıp ⌘V ile yapıştır", "Input box not found: the text is on the clipboard, click the page and paste with ⌘V")
        }
        return nil
    }

    @MainActor static var focusedInput = false

    /// Tarayıcıda odaktaki öğe bir metin alanı (adres çubuğu değil, sayfadaki kutu) olana kadar bekler.
    @MainActor static func waitForInput(pid: pid_t) async -> Bool {
        guard pid != 0 else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        for _ in 0..<40 {
            var ref: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &ref) == .success, let el = ref {
                var role: CFTypeRef?; AXUIElementCopyAttributeValue(el as! AXUIElement, kAXRoleAttribute as CFString, &role)
                var dom: CFTypeRef?; AXUIElementCopyAttributeValue(el as! AXUIElement, "AXDOMIdentifier" as CFString, &dom)
                var desc: CFTypeRef?; AXUIElementCopyAttributeValue(el as! AXUIElement, kAXDescriptionAttribute as CFString, &desc)
                Log.w("odak: role=\(role as? String ?? "-") dom=\(dom as? String ?? "-") desc=\(desc as? String ?? "-")")
                let r = role as? String ?? ""
                let isAddress = ((desc as? String) ?? "").lowercased().contains("adres") || ((desc as? String) ?? "").lowercased().contains("address")
                if (r == "AXTextArea" || r == "AXTextField" || r == "AXComboBox") && !isAddress { return true }
            }
            try? await Task.sleep(for: .milliseconds(400))
        }
        return false
    }

    static func paste() {
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: down)
            e?.flags = .maskCommand; e?.post(tap: .cghidEventTap)
        }
    }
}
