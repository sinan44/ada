import SwiftUI
import AppKit
import Carbon.HIToolbox
import ServiceManagement
import Darwin

// MARK: - Görev 11: Ayarlar penceresi, dil, kısayol kaydedici, bilgi ipucu

extension Notification.Name {
    static let adaApplyPrefs = Notification.Name("ada.applyPrefs")
}

/// Tüm basit tercihler tek yerden: değişince arayüz yenilenir, uygulama (kısayollar, köprü, pano...) haberdar edilir.
@MainActor
final class PrefStore: ObservableObject {
    static let shared = PrefStore()
    func bool(_ k: String, _ def: Bool) -> Bool { (UserDefaults.standard.object(forKey: k) as? Bool) ?? def }
    func str(_ k: String, _ def: String) -> String { UserDefaults.standard.string(forKey: k) ?? def }
    func set(_ k: String, _ v: Any, apply: Bool = true) {
        UserDefaults.standard.set(v, forKey: k); objectWillChange.send()
        if apply { NotificationCenter.default.post(name: .adaApplyPrefs, object: nil) }
    }
    func b(_ k: String, _ def: Bool) -> Binding<Bool> { Binding(get: { self.bool(k, def) }, set: { self.set(k, $0) }) }
    func s(_ k: String, _ def: String) -> Binding<String> { Binding(get: { self.str(k, def) }, set: { self.set(k, $0) }) }
}

/// Arayüz dili: "auto" = sistem dili (Türkçe değilse İngilizce).
enum Lang {
    static var pref: String { UserDefaults.standard.string(forKey: "lang") ?? "auto" }
    static var isTR: Bool {
        switch pref { case "tr": return true; case "en": return false
        default: return (Locale.preferredLanguages.first ?? "tr").hasPrefix("tr") }
    }
}
func L(_ tr: String, _ en: String) -> String { Lang.isTR ? tr : en }

// MARK: - Çift basış kısayolları

/// Çift basışla tetiklenen tuşlar. Option kullanılmaz (Claude masaüstü), Shift/sol Cmd/Fn güvenli değil.
enum DKey: String, CaseIterable {
    case ctrl, ctrlL, ctrlR, cmdR
    var title: String {
        switch self { case .ctrl: L("Ctrl (sol veya sağ)", "Ctrl (left or right)"); case .ctrlL: L("Sol Ctrl", "Left Ctrl")
        case .ctrlR: L("Sağ Ctrl", "Right Ctrl"); case .cmdR: L("Sağ ⌘ (Cmd)", "Right ⌘ (Cmd)") }
    }
    var short: String { switch self { case .ctrl: "⌃"; case .ctrlL: "sol ⌃"; case .ctrlR: L("sağ ⌃", "right ⌃"); case .cmdR: L("sağ ⌘", "right ⌘") } }
    func overlaps(_ o: DKey) -> Bool {
        if self == o { return true }
        let ctrls: [DKey] = [.ctrl, .ctrlL, .ctrlR]
        return ctrls.contains(self) && ctrls.contains(o) && (self == .ctrl || o == .ctrl)
    }
    static func load(_ k: String, _ def: DKey) -> DKey { DKey(rawValue: UserDefaults.standard.string(forKey: k) ?? "") ?? def }
    static let shotKey = "hk.shot", selKey = "hk.sel"
    /// Tuş kodundan seçenek; nil = desteklenmiyor. reason: neden olmadığı.
    static func from(code: UInt16) -> (DKey?, String) {
        switch code {
        case 59: return (.ctrlL, "")
        case 62: return (.ctrlR, "")
        case 54: return (.cmdR, "")
        case 58, 61: return (nil, L("Option, Claude masaüstü uygulamasının kısayoludur; çakışır.", "Option is used by the Claude desktop app; it would conflict."))
        case 55: return (nil, L("Sol ⌘ bütün uygulama kısayollarında kullanılır; yanlışlıkla tetiklenir.", "Left ⌘ is part of every app shortcut; it would trigger by accident."))
        case 56, 60: return (nil, L("Shift yazarken sürekli basılır; yanlışlıkla tetiklenir.", "Shift is pressed constantly while typing; it would trigger by accident."))
        case 63: return (nil, L("Fn tuşu sistemin dikte / emoji kısayolu ile çakışır.", "Fn conflicts with the system dictation / emoji shortcut."))
        case 57: return (nil, L("Caps Lock kısayol için uygun değil.", "Caps Lock is not suitable as a shortcut."))
        default: return (nil, L("Çift basış için Ctrl ya da sağ ⌘ seç.", "Choose Ctrl or right ⌘ for double-press."))
        }
    }
}

// MARK: - Birleşik kısayollar (⌃⌥V, ⌃⌥N)

enum AccelKey: String {
    case paste = "accel.key.paste", note = "accel.key.note"
    var defaultValue: String { self == .paste ? "9|6144|V" : "45|6144|N" }
    var title: String { self == .paste ? L("Düz yapıştır", "Paste plain text") : L("Hızlı not", "Quick note") }
    var id: UInt32 { self == .paste ? 1 : 2 }
    var raw: String { UserDefaults.standard.string(forKey: rawValue) ?? defaultValue }
    var code: UInt32 { UInt32(raw.split(separator: "|")[0]) ?? 9 }
    var mods: UInt32 { UInt32(raw.split(separator: "|")[1]) ?? 6144 }
    var label: String { String(raw.split(separator: "|").last ?? "") }
    var display: String { Self.modString(mods) + label }
    static func modString(_ m: UInt32) -> String {
        (m & UInt32(controlKey) != 0 ? "⌃" : "") + (m & UInt32(optionKey) != 0 ? "⌥" : "")
            + (m & UInt32(shiftKey) != 0 ? "⇧" : "") + (m & UInt32(cmdKey) != 0 ? "⌘" : "")
    }
    static func carbon(_ f: NSEvent.ModifierFlags) -> UInt32 {
        (f.contains(.control) ? UInt32(controlKey) : 0) | (f.contains(.option) ? UInt32(optionKey) : 0)
            | (f.contains(.shift) ? UInt32(shiftKey) : 0) | (f.contains(.command) ? UInt32(cmdKey) : 0)
    }

    /// Çakışma varsa kullanıcıya gösterilecek açıklama; yoksa nil.
    @MainActor
    static func conflict(code: UInt32, mods: UInt32, for me: AccelKey) -> String? {
        let c = UInt32(cmdKey), s = UInt32(shiftKey), ct = UInt32(controlKey)
        guard mods & (c | ct) != 0 else {
            return L("En az ⌃ (Ctrl) ya da ⌘ içermeli; yoksa yazı yazarken tetiklenir.", "Must include ⌃ (Ctrl) or ⌘; otherwise it triggers while typing.")
        }
        if mods == c | s, code == 23 { return L("⌘⇧5 kullanılamaz (sistemin ekran kaydı kısayolu).", "⌘⇧5 can't be used (system screen capture).") }
        if mods == ct | s, code == 1 { return L("⌃⇧S kullanılamaz (Chrome / Adobe ile çakışır).", "⌃⇧S can't be used (conflicts with Chrome / Adobe).") }
        let reserved: [UInt32: String] = [12: "Q", 13: "W", 8: "C", 9: "V", 7: "X", 6: "Z", 0: "A", 4: "H", 46: "M", 48: "Tab", 49: L("Boşluk", "Space"), 1: "S", 3: "F", 35: "P", 31: "O", 45: "N", 17: "T", 15: "R", 5: "G"]
        if mods == c, let n = reserved[code] { return L("⌘\(n) hemen her uygulamada kullanılır.", "⌘\(n) is used in almost every app.") }
        if let m = systemShortcut(code: Int(code), mods: mods) { return L("Sistem kısayoluyla çakışıyor: \(m)", "Conflicts with a system shortcut: \(m)") }
        let other: AccelKey = me == .paste ? .note : .paste
        if other.code == code && other.mods == mods { return L("Bu tuş zaten \"\(other.title)\" için kullanılıyor.", "This key is already used for \"\(other.title)\".") }
        return nil
    }

    /// macOS'un kendi kısayolları (Sistem Ayarları › Klavye): açık olanlarla karşılaştırır.
    static func systemShortcut(code: Int, mods: UInt32) -> String? {
        guard let d = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any] else { return nil }
        var ns = 0
        if mods & UInt32(cmdKey) != 0 { ns |= 1 << 20 }; if mods & UInt32(shiftKey) != 0 { ns |= 1 << 17 }
        if mods & UInt32(controlKey) != 0 { ns |= 1 << 18 }; if mods & UInt32(optionKey) != 0 { ns |= 1 << 19 }
        for (id, v) in d {
            guard let e = v as? [String: Any], (e["enabled"] as? Bool) ?? ((e["enabled"] as? Int) == 1),
                  let val = e["value"] as? [String: Any], let p = val["parameters"] as? [Any], p.count >= 3,
                  let kc = p[1] as? Int, let m = p[2] as? Int else { continue }
            if kc == code && (m & 0x1E0000) == ns { return L("macOS kısayolu (no. \(id))", "macOS shortcut (no. \(id))") }
        }
        return nil
    }
}

// MARK: - Ayarlar penceresi

enum SettingsNav { static var initial = 0 }

struct SettingsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var P = PrefStore.shared
    @State private var tab = SettingsNav.initial

    static let items: [(String, String, String)] = [
        ("gearshape.fill", "Genel", "General"), ("circle.grid.3x3.fill", L("Ada ikonları", "Island icons"), "Island icons"), ("sparkles", "Yapay zekâ", "AI"),
        ("keyboard.fill", L("Kısayollar", "Shortcuts"), "Shortcuts"), ("bell.fill", "Bildirimler", "Notifications"), ("square.stack.3d.up.fill", L("Modüller", "Modules"), "Modules"),
        ("wand.and.stars", L("Sihirli araç", "Magic tool"), "Magic tool"), ("lock.shield.fill", "Gizlilik", "Privacy"), ("info.circle.fill", L("Hakkında", "About"), "About")]

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(Self.items.enumerated()), id: \.offset) { i, it in
                    Button { tab = i } label: {
                        HStack(spacing: 8) {
                            Image(systemName: it.0).frame(width: 20).foregroundStyle(tab == i ? .white : .accentColor)
                            Text(L(it.1, it.2)).foregroundStyle(tab == i ? .white : .primary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(tab == i ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(10).frame(width: 190).background(.ultraThinMaterial)
            Divider()
            Group {
                switch tab {
                case 0: GeneralTab(state: state)
                case 1: IconsTab(state: state)
                case 2: AITab(state: state)
                case 3: ShortcutsTab(state: state)
                case 4: NotifyTab(state: state)
                case 5: ModulesTab(state: state)
                case 6: MagicTab(state: state)
                case 7: PrivacyTab(state: state)
                default: AboutTab()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 760, idealWidth: 800, minHeight: 500, idealHeight: 580)
    }
}

/// Tema seçici: her temanın küçük önizlemesi (gradyan + alt çizgi + ikon noktaları).
private struct ThemePicker: View {
    @ObservedObject var state: AppState
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
            ForEach(Theme.allCases, id: \.self) { t in
                VStack(spacing: 4) {
                    ZStack(alignment: .bottom) {
                        Color.black
                        LinearGradient(colors: t.colors.map { $0.opacity(0.28) }, startPoint: .leading, endPoint: .trailing)
                        HStack(spacing: 5) { ForEach(0..<3) { Circle().fill(t.colors[$0]).frame(width: 8, height: 8) }
                            Text("42%").font(.system(size: 9, weight: .medium, design: t.mono ? .monospaced : .rounded)).foregroundStyle(.white.opacity(0.7)) }
                            .frame(maxHeight: .infinity)
                        LinearGradient(colors: t.colors, startPoint: .leading, endPoint: .trailing).frame(height: 2.5)
                    }
                    .frame(height: 34).clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10))
                    .overlay(UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10).stroke(state.theme == t ? Color.accentColor : .clear, lineWidth: 2))
                    Text(t.name).font(.caption).fontWeight(state.theme == t ? .semibold : .regular)
                }.contentShape(Rectangle()).onTapGesture { state.theme = t }
            }
        }.padding(.vertical, 4)
    }
}

private struct Hint: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

// Genel
private struct GeneralTab: View {
    @ObservedObject var state: AppState
    @ObservedObject var P = PrefStore.shared
    @State private var ax = AXIsProcessTrusted()
    @State private var scr = CGPreflightScreenCaptureAccess()
    var body: some View {
        Form {
            Section(L("Görünüm", "Appearance")) {
                Picker(L("Dil", "Language"), selection: P.s("lang", "auto")) {
                    Text(L("Sistem dili", "System language")).tag("auto"); Text("Türkçe").tag("tr"); Text("English").tag("en")
                }
                Hint(L("Dil; ayarlar, yardım, bilgi ipucu ve yapay zekâya giden hazır promptların (Çevir, Düzelt, Özetle) cevap dili için geçerlidir.",
                       "Language applies to settings, help, the info tip and the reply language of ready-made prompts (Translate, Fix, Summarize)."))
                ThemePicker(state: state)
                Toggle(L("Sabit açık (ada hep genişlemiş kalır)", "Always expanded (island stays open)"), isOn: $state.pinned)
            }
            Section(L("Başlangıç", "Startup")) {
                Toggle(L("Mac açılınca Ada'yı başlat", "Start Ada when you log in"), isOn: P.b("launch.login", true))
            }
            Section(L("İzinler", "Permissions")) {
                permRow(L("Erişilebilirlik (yapıştırma, kısaltmalar)", "Accessibility (pasting, snippets)"), ax,
                        "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                permRow(L("Ekran Kaydı (ekran görüntüsü)", "Screen Recording (screenshots)"), scr,
                        "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
                Hint(L("Mikrofon ve Konuşma Tanıma izinlerini kurulum sihirbazından verebilirsin. Ada yalnızca gerekenleri ister.",
                       "You can grant Microphone and Speech Recognition from the setup wizard. Ada asks only for what it needs."))
                Button(L("Kurulum sihirbazını aç…", "Open setup wizard…")) { NotificationCenter.default.post(name: .adaOpenSetup, object: nil) }
                Button(L("Durumu yenile", "Refresh status")) { ax = AXIsProcessTrusted(); scr = CGPreflightScreenCaptureAccess() }
            }
            Section(L("Yardım", "Help")) {
                HStack {
                    Button(L("Tüm özellikleri anlat…", "Explain every feature…")) { NotificationCenter.default.post(name: .adaOpenHelp, object: nil) }
                    Spacer()
                    Button(L("Ada'dan çık", "Quit Ada"), role: .destructive) { NSApp.terminate(nil) }
                }
                Text("Ada \(AdaInfo.version) · " + L("Veriler yalnızca bu Mac'te tutulur; otomatik güncelleme ve izinsiz indirme yoktur.",
                                      "Data stays on this Mac; no auto-update and no unrequested downloads.")).font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
    @ViewBuilder func permRow(_ t: String, _ ok: Bool, _ url: String) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(ok ? .green : .orange)
            Text(t)
            Spacer()
            if !ok { Button(L("Aç", "Open")) { NSWorkspace.shared.open(URL(string: url)!) } }
        }
    }
}

// Ada ikonları
private struct IconsTab: View {
    @ObservedObject var state: AppState
    static let core: [Slot] = [.ai, .clip, .ask, .folder, .tools, .templates, .shelf, .magic, .cpu, .ram]
    var body: some View {
        Form {
            Section(L("Adada görünenler", "Shown on the island")) {
                ForEach(Self.core, id: \.self) { s in
                    Toggle(isOn: state.slotBinding(s)) {
                        VStack(alignment: .leading, spacing: 1) { Text(s.localTitle); Text(s.localDesc).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                Hint(L("Sıra sabittir (soldan sağa: yapay zekâ, pano, sor, klasör, araçlar, şablonlar, raf, sihirli araç, CPU, RAM). Kapatılan ikon yer kaplamaz, ada daralır. Kapatılan özellik arka planda çalışmaz.",
                       "Order is fixed (left to right: AI, clipboard, ask, folder, tools, templates, shelf, magic tool, CPU, RAM). A hidden icon takes no space and the island shrinks. A disabled feature does no background work."))
            }
            Section(L("Pano geçmişi", "Clipboard history")) {
                Toggle(L("Kopyalananları topla (kapalıyken pano izlenmez)", "Collect copied items (clipboard is not watched when off)"), isOn: PrefStore.shared.b("feat.clip", true))
            }
        }.formStyle(.grouped)
    }
}

extension Slot {
    var localTitle: String {
        switch self {
        case .ai: L("Yapay zekâ", "AI"); case .clip: L("Pano", "Clipboard"); case .ask: L("Sor", "Ask"); case .folder: L("Klasör kısayolları", "Folder shortcuts")
        case .tools: L("Araçlar (hızlandırıcılar)", "Tools (accelerators)"); case .templates: L("Şablonlar", "Templates"); case .cpu: "CPU %"; case .ram: "RAM %"
        case .music: L("Müzik (çalarken)", "Music (while playing)"); case .calendar: L("Takvim: sıradaki toplantı", "Calendar: next meeting"); case .timer: L("Pomodoro (çalışırken)", "Pomodoro (while running)")
        case .shelf: L("Dosya rafı", "File shelf"); case .magic: L("Sihirli araç", "Magic tool"); case .downloads: L("Son indirilenler", "Recent downloads"); case .alert: L("Kaynak uyarısı", "Resource alert")
        }
    }
    var localDesc: String {
        switch self {
        case .ai: L("Açık olan yapay zekâ uygulamasının logosu; tıkla, öne gelsin.", "Logo of the running AI app; click to bring it to front.")
        case .clip: L("Pano geçmişi, arama, kalıcı kayıt.", "Clipboard history, search, permanent storage.")
        case .ask: L("Soru yaz ya da söyle, yapay zekâya yapıştır.", "Type or dictate a question and paste it into an AI.")
        case .folder: L("Klasör ve dosya kısayolların.", "Your folder and file shortcuts.")
        case .tools: L("Düz yapıştır, hızlı not, dönüştür, kısaltmalar.", "Plain paste, quick note, transform, snippets.")
        case .templates: L("Hazır prompt ve e-posta kalıpları.", "Ready-made prompt and email templates.")
        case .shelf: L("Dosyaları geçici park et, AirDrop ile gönder.", "Park files temporarily, send via AirDrop.")
        case .magic: L("Görsel ve belge küçült / dönüştür / sayfa seç.", "Shrink / convert images and documents, pick pages.")
        case .cpu: L("İşlemci kullanımı.", "Processor usage."); case .ram: L("Bellek kullanımı.", "Memory usage.")
        default: ""
        }
    }
}

// Yapay zekâ
private struct AITab: View {
    @ObservedObject var state: AppState
    @ObservedObject var P = PrefStore.shared
    var body: some View {
        Form {
            Section(L("Gönderim hedefi", "Send target")) {
                Picker(L("Varsayılan yapay zekâ", "Default AI"), selection: $state.shotTarget) { ForEach(AI.allCases, id: \.self) { Text($0.name).tag($0) } }
                Hint(L("Ekran görüntüsü, Sor ve seçili metin menüsünde öne çıkan hedef. Gönderim her zaman senin tıklamanla olur; Ada metni yapıştırır, göndermeyi sana bırakır.",
                       "The highlighted target for screenshots, Ask and the selected-text menu. Sending always needs your click; Ada pastes the text and leaves sending to you."))
            }
            Section(L("Nasıl açılsın?", "How to open")) {
                ForEach(AI.allCases, id: \.self) { a in
                    let installed = !a.bundle.isEmpty && NSWorkspace.shared.urlForApplication(withBundleIdentifier: a.bundle) != nil
                    Picker(a.name, selection: Binding(get: { Prefs.openMode(a) }, set: { Prefs.setOpenMode(a, $0); P.objectWillChange.send(); if a == state.shotTarget { state.shotOpen = $0 } })) {
                        Text(L("Tarayıcıdan", "In browser")).tag("web")
                        Text(installed ? L("Masaüstü uygulamasından", "In desktop app") : L("Masaüstü uygulaması (kurulu değil)", "Desktop app (not installed)")).tag("app").disabled(!installed)
                    }
                }
                Picker(L("Tarayıcı", "Browser"), selection: P.s("ai.browser", "")) {
                    Text(L("Sistem varsayılanı", "System default") + " (\(Prefs.browserName(Prefs.systemBrowserID())))").tag("")
                    ForEach(Prefs.browsers(), id: \.id) { Text($0.name).tag($0.id) }
                }
                Hint(L("İlk kurulumda hepsi sistemin varsayılan tarayıcısıyla açılır. Gemini'nin masaüstü uygulaması olmadığından hep tarayıcıdan açılır. Site arayüzü değişirse yapıştırma bozulabilir.",
                       "On first run everything opens in your system default browser. Gemini has no desktop app, so it always opens in the browser. Pasting may break if a website changes its layout."))
            }
            Section(L("Terminal / kod araçları", "Terminal / coding tools")) {
                Toggle(L("Araç bildirimlerini al (yerel soket)", "Receive tool notifications (local socket)"), isOn: P.b("feat.bridge", true))
                HStack {
                    Button(L("Claude Code bağlantısını kur", "Connect Claude Code")) { let r = HookInstaller.install(); state.toast(r.hasPrefix("!") ? String(r.dropFirst()) : r) }
                    Button(L("Kaldır", "Remove")) { state.toast(HookInstaller.install(remove: true)) }
                }
                Hint(L("Diğer araçlar (OpenCode, Codex, Gemini CLI…) kendi hook ayarından şunu çağırır:", "Other tools (OpenCode, Codex, Gemini CLI…) call this from their own hook settings:"))
                Text("\"\(Bundle.main.executablePath ?? "Ada")\" notify --tool Codex --event done --message \"…\"").font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
            }
        }.formStyle(.grouped)
    }
}

// Kısayollar
private struct ShortcutsTab: View {
    @ObservedObject var state: AppState
    @ObservedObject var accel: AccelStore
    @ObservedObject var P = PrefStore.shared
    init(state: AppState) { self.state = state; accel = state.accel }
    var body: some View {
        Form {
            Section(L("Çift basış", "Double press")) {
                DoubleRow(title: L("Ekran görüntüsü", "Screenshot"), detail: L("Alan seç → yapay zekâya gönder / yazıya çevir", "Select area → send to AI / extract text"),
                          key: DKey.shotKey, def: .ctrl, other: DKey.selKey, otherDef: .cmdR, onKey: "feat.shot")
                DoubleRow(title: L("Seçili metin menüsü", "Selected-text menu"), detail: L("Claude'a sor · Çevir · Düzelt · Özetle", "Ask Claude · Translate · Fix · Summarize"),
                          key: DKey.selKey, def: .cmdR, other: DKey.shotKey, otherDef: .ctrl, onKey: "feat.sel")
                Hint(L("0,45 sn içinde iki kez bas; arada başka tuş olmamalı. Option, Shift, sol ⌘ ve Fn seçilemez (çakışır / yanlışlıkla tetiklenir).",
                       "Press twice within 0.3 s with no other key in between. Option, Shift, left ⌘ and Fn can't be chosen (conflicts / accidental triggers)."))
            }
            Section(L("Ek global kısayollar", "Extra global shortcuts")) {
                Toggle(L("Ek kısayolları aç (varsayılan kapalı; çakışma riski)", "Enable extra shortcuts (off by default; may conflict)"), isOn: $accel.hotkeysOn)
                ComboRow(which: .paste, enabled: accel.hotkeysOn)
                ComboRow(which: .note, enabled: accel.hotkeysOn)
                Hint(L("Cmd+Shift+5 ve Ctrl+Shift+S atanamaz. Ada, macOS'un kendi kısayollarına ve başka uygulamaların kayıtlı tuşlarına bakıp çakışmayı bildirir.",
                       "Cmd+Shift+5 and Ctrl+Shift+S can't be assigned. Ada checks macOS's own shortcuts and other apps' registered keys and reports conflicts."))
            }
            Section(L("Metin kısaltmaları", "Text snippets")) {
                Toggle(L("Yazarken kısaltmaları genişlet (;mail, ;imza…)", "Expand snippets while typing (;mail, ;imza…)"), isOn: $accel.expandOn)
                Hint(L("Kısaltmaları Araçlar panelinden düzenlersin. Şifre alanlarında, şifre yöneticisi ve banka uygulamalarında çalışmaz; yazdıkların kaydedilmez.",
                       "Edit snippets in the Tools panel. They never work in password fields, password managers or banking apps; keystrokes are not stored."))
            }
        }.formStyle(.grouped)
    }
}

private struct DoubleRow: View {
    let title: String, detail: String, key: String, def: DKey, other: String, otherDef: DKey, onKey: String
    @ObservedObject var P = PrefStore.shared
    @State private var recording = false
    @State private var warn: String?
    @State private var mon: Any?
    var body: some View {
        let cur = DKey.load(key, def)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle(isOn: P.b(onKey, true)) { VStack(alignment: .leading, spacing: 1) { Text(title); Text(detail).font(.caption).foregroundStyle(.secondary) } }
                Spacer()
                Text(recording ? L("Tuşa bas… (Esc: iptal)", "Press a key… (Esc: cancel)") : L("Çift ", "Double ") + cur.title)
                    .font(.system(size: 12, weight: .medium)).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                Button(recording ? L("Vazgeç", "Cancel") : L("Kaydet", "Record")) { recording ? stop() : start() }
                if cur != def && !recording { Button(L("Sıfırla", "Reset")) { P.set(key, def.rawValue); warn = nil } }
            }
            if let w = warn { Label(w, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange) }
        }
        .onDisappear { stop() }
    }
    func start() {
        warn = nil; recording = true
        mon = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { e in
            if e.type == .keyDown {
                if e.keyCode == 53 { stop() } else { warn = L("Bu bir değiştirici tuş değil: Ctrl ya da sağ ⌘'ye bas.", "Not a modifier key: press Ctrl or right ⌘.") }
                return nil
            }
            guard !e.modifierFlags.intersection([.command, .control, .option, .shift, .function, .capsLock]).isEmpty else { return nil }   // bırakma
            let (k, why) = DKey.from(code: e.keyCode)
            guard let k else { warn = why + " " + L("Başka tuş seç.", "Pick another key."); return nil }
            let o = DKey.load(other, otherDef)
            if k.overlaps(o) { warn = L("\(k.title) zaten diğer kısayol için kullanılıyor (\(o.title)). Başka tuş seç.", "\(k.title) is already used by the other shortcut (\(o.title)). Pick another key."); return nil }
            P.set(key, k.rawValue); stop(); return nil
        }
    }
    func stop() { if let m = mon { NSEvent.removeMonitor(m) }; mon = nil; recording = false }
}

private struct ComboRow: View {
    let which: AccelKey, enabled: Bool
    @ObservedObject var P = PrefStore.shared
    @State private var recording = false
    @State private var warn: String?
    @State private var mon: Any?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(which.title)
                Spacer()
                Text(recording ? L("Tuşlara bas… (Esc: iptal)", "Press keys… (Esc: cancel)") : which.display)
                    .font(.system(size: 12, weight: .medium)).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                Button(recording ? L("Vazgeç", "Cancel") : L("Kaydet", "Record")) { recording ? stop() : start() }
                if which.raw != which.defaultValue && !recording { Button(L("Sıfırla", "Reset")) { P.set(which.rawValue, which.defaultValue); warn = nil } }
            }
            if let w = warn { Label(w, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange) }
        }
        .disabled(!enabled).opacity(enabled ? 1 : 0.5)
        .onDisappear { stop() }
    }
    func start() {
        warn = nil; recording = true
        mon = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { e in
            if e.keyCode == 53 { stop(); return nil }
            let mods = AccelKey.carbon(e.modifierFlags.intersection([.command, .control, .option, .shift]))
            if let w = AccelKey.conflict(code: UInt32(e.keyCode), mods: mods, for: which) { warn = w + " " + L("Başka kısayol seç.", "Pick another shortcut."); return nil }
            // Başka uygulama aynı tuşu kaydetmiş mi? Önce Ada'nın kendi kayıtlarını bırak, dene.
            GlobalKeys.unregisterAll()
            let ok = GlobalKeys.register(id: 99, code: UInt32(e.keyCode), mods: mods) {}
            GlobalKeys.unregisterAll()
            if !ok { warn = L("Bu tuşu başka bir uygulama kullanıyor. Başka kısayol seç.", "Another app is already using this key. Pick another shortcut."); P.set("accel.keys.reapply", Date().timeIntervalSince1970); return nil }
            let label = (e.charactersIgnoringModifiers ?? "?").uppercased()
            P.set(which.rawValue, "\(e.keyCode)|\(mods)|\(label)")
            stop(); return nil
        }
    }
    func stop() { if let m = mon { NSEvent.removeMonitor(m) }; mon = nil; recording = false; NotificationCenter.default.post(name: .adaApplyPrefs, object: nil) }
}

// Bildirimler
private struct NotifyTab: View {
    @ObservedObject var state: AppState
    @ObservedObject var P = PrefStore.shared
    static let sounds: [String] = ((try? FileManager.default.contentsOfDirectory(atPath: "/System/Library/Sounds")) ?? [])
        .filter { $0.hasSuffix(".aiff") }.map { String($0.dropLast(5)) }.sorted()
    var body: some View {
        Form {
            Section(L("Ses", "Sound")) {
                Toggle(L("Uzun iş bitince / izin isteyince ses çal", "Play a sound when long work ends / permission is requested"), isOn: P.b("notify.sound", true))
                HStack {
                    Picker(L("Ses", "Sound"), selection: P.s("notify.soundName", "Glass")) { ForEach(Self.sounds, id: \.self) { Text($0).tag($0) } }
                    Button { NSSound(named: P.str("notify.soundName", "Glass"))?.play() } label: { Label(L("Dinle", "Preview"), systemImage: "speaker.wave.2.fill") }
                }.disabled(!P.bool("notify.sound", true))
            }
            Section(L("Animasyon", "Animation")) {
                Toggle(L("Bildirimde ada animasyon yapsın", "Animate the island on notifications"), isOn: P.b("notify.anim", true))
                HStack {
                    Picker(L("Tür", "Type"), selection: P.s("notify.animType", "grow")) {
                        Text(L("Büyü", "Grow")).tag("grow"); Text(L("Parıltı", "Glow")).tag("glow"); Text(L("Zıpla", "Bounce")).tag("bounce")
                    }
                    Button { state.notify(force: true) } label: { Label(L("Dene", "Try"), systemImage: "play.fill") }
                }.disabled(!P.bool("notify.anim", true))
                Hint(L("Ses ve animasyon birbirinden bağımsızdır; ikisi de yalnızca uzun iş bitince, izin isteyince ve seni beklerken çalışır.",
                       "Sound and animation are independent; both only fire when long work ends, a permission is requested or a tool is waiting for you."))
            }
        }.formStyle(.grouped)
    }
}

// Modüller
private struct ModulesTab: View {
    @ObservedObject var state: AppState
    @ObservedObject var pomo: PomodoroStore
    @ObservedObject var P = PrefStore.shared
    init(state: AppState) { self.state = state; pomo = state.pomodoro }
    var body: some View {
        Form {
            Section(L("Modüller", "Modules")) {
                ForEach([Slot.music, .calendar, .timer, .downloads, .alert], id: \.self) { s in
                    Toggle(isOn: state.slotBinding(s)) {
                        VStack(alignment: .leading, spacing: 1) { Text(s.localTitle); Text(Self.note(s)).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                Hint(L("Müzik, Pomodoro ve indirilenler yalnızca aktifken adada görünür; kapalıyken hiçbir arka plan işi yapmaz.",
                       "Music, Pomodoro and downloads show only while active; when off they do no background work."))
            }
            Section(L("Kaynak uyarısı eşikleri", "Resource alert thresholds")) {
                Picker(L("İşlemci: bir uygulama şundan fazlasını kullanırsa", "CPU: when one app uses more than"), selection: $state.alertCPU) {
                    ForEach([15, 25, 30, 40, 60], id: \.self) { Text("%\($0)").tag($0) } }
                Picker(L("RAM: bir uygulama şundan fazlasını kullanırsa", "RAM: when one app uses more than"), selection: $state.alertRAM) {
                    ForEach([15, 25, 35, 50], id: \.self) { Text("%\($0)").tag($0) } }
                Picker(L("Ne kadar sürerse uyar", "Warn after"), selection: Binding(get: { Int(state.watch.minSec) }, set: { P.set("alert.minSec", Double($0), apply: false) })) {
                    Text(L("1 dk", "1 min")).tag(60); Text(L("2 dk", "2 min")).tag(120); Text(L("5 dk", "5 min")).tag(300); Text(L("10 dk", "10 min")).tag(600) }
                Hint(L("Sistem geneli 10 sn'de bir bakılır; süreç bazlı ölçüm yalnızca eşik aşılınca yapılır.", "System-wide check every 10 s; per-process measurement only when a threshold is exceeded."))
            }
            Section(L("Pomodoro", "Pomodoro")) {
                Stepper(L("Odak süresi: \(state.pomodoro.workMin) dk", "Focus length: \(state.pomodoro.workMin) min"), value: Binding(get: { state.pomodoro.workMin }, set: { state.pomodoro.workMin = $0 }), in: 5...90, step: 5)
            }
            Section(L("Tarayıcıdan çalan müzik", "Music playing in a browser")) {
                Text(L("YouTube Music gibi tarayıcı müzikleri gösterilemiyor: macOS'un \"şu an çalan\" arayüzü (MediaRemote) 15.4'ten beri üçüncü taraf uygulamalara kapalı, tarayıcı sekmesini okumak ise sürekli yoklama ve Otomasyon izni gerektirir (pil ve RAM maliyeti). Apple Music ve Spotify desteklenir.",
                       "Browser music such as YouTube Music can't be shown: macOS's Now Playing interface (MediaRemote) has been closed to third-party apps since 15.4, and reading browser tabs would need constant polling plus Automation permission (battery and RAM cost). Apple Music and Spotify are supported."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.formStyle(.grouped)
    }
    static func note(_ s: Slot) -> String {
        switch s {
        case .music: L("Apple Music ve Spotify'ın çalan parçası; düğmeler.", "Now playing in Apple Music and Spotify; controls.")
        case .calendar: L("İzin ister (takvim okuma). Varsayılan kapalı.", "Asks for calendar read access. Off by default.")
        case .timer: L("Odak / mola sayacı.", "Focus / break timer.")
        case .downloads: L("Son 1 saatte inenler.", "Files downloaded in the last hour.")
        default: L("Bir uygulama uzun süre işlemciyi / RAM'i yorarsa adada haber verir.", "Warns on the island when an app strains CPU / RAM for long.")
        }
    }
}

// Sihirli araç
private struct MagicTab: View {
    @ObservedObject var state: AppState
    @ObservedObject var m: MagicStore
    init(state: AppState) { self.state = state; m = state.magic }
    var body: some View {
        Form {
            Section(L("Çıktı klasörü", "Output folder")) {
                HStack {
                    Image(systemName: "folder.fill")
                    Text(m.libraryDir?.path ?? L("Henüz seçilmedi (ilk dosyada sorulur)", "Not chosen yet (asked on first file)")).lineLimit(2).truncationMode(.middle)
                    Spacer()
                }
                HStack {
                    Button(L("Klasör seç…", "Choose folder…")) { m.pickLibrary() }
                    if let u = m.libraryDir { Button(L("Finder'da göster", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([u]) } }
                    if m.libraryDir != nil { Button(L("Seçimi sıfırla", "Reset choice")) { m.resetLibrary() } }
                }
                Hint(L("Orijinal dosyalar asla değiştirilmez; sonuçlar yalnızca bu klasöre yazılır ve panoya eklenir. Ada başka hiçbir klasöre yazmaz, taşımaz, silmez.",
                       "Originals are never modified; results are written only to this folder and added to the clipboard. Ada writes, moves or deletes nothing elsewhere."))
            }
        }.formStyle(.grouped)
    }
}

// Gizlilik
private struct PrivacyTab: View {
    @ObservedObject var state: AppState
    @ObservedObject var P = PrefStore.shared
    var body: some View {
        let mine = UserDefaults.standard.stringArray(forKey: "privacy.excluded") ?? []
        Form {
            Section(L("Her zaman hariç tutulanlar", "Always excluded")) {
                Text(L("Şifre yöneticileri (1Password, Bitwarden, LastPass, Dashlane, Anahtar Zinciri, Parolalar, KeePassXC, Enpass, Keeper, NordPass, Proton Pass), adında \"banka / bank / parola / şifre / password\" geçen uygulamalar ve şifre yöneticisinin \"gizli\" işaretlediği kopyalar asla kaydedilmez; bu uygulamalarda kısaltma da çalışmaz.",
                       "Password managers (1Password, Bitwarden, LastPass, Dashlane, Keychain Access, Passwords, KeePassXC, Enpass, Keeper, NordPass, Proton Pass), apps whose name contains \"bank / password\", and items a password manager marks concealed are never recorded; snippets don't expand there either."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section(L("Senin eklediklerin", "Added by you")) {
                if mine.isEmpty { Text(L("Henüz yok.", "None yet.")).foregroundStyle(.secondary) }
                ForEach(mine, id: \.self) { id in
                    HStack {
                        Text(Prefs.appName(id)); Text(id).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Kaldır", "Remove")) { P.set("privacy.excluded", mine.filter { $0 != id }, apply: false) }
                    }
                }
                Button(L("Uygulama ekle…", "Add app…")) { add() }
                Hint(L("Eklenen uygulamadayken kopyalananlar panoya kaydedilmez ve kısaltmalar çalışmaz.", "Anything copied while that app is in front is not recorded and snippets don't expand."))
            }
            Section(L("Veri", "Data")) {
                Text(L("Tüm veri bu Mac'te kalır (Application Support/Ada). OCR ve dikte cihaz üstünde çalışır. İnternete yalnızca senin seçtiğin yapay zekâya, senin tıklamanla gönderim yapılır.",
                       "All data stays on this Mac (Application Support/Ada). OCR and dictation run on-device. The only network use is sending to the AI you pick, on your click."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.formStyle(.grouped)
    }
    func add() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]; p.directoryURL = URL(fileURLWithPath: "/Applications"); p.allowsMultipleSelection = false
        p.prompt = L("Hariç tut", "Exclude")
        guard p.runModal() == .OK, let u = p.url, let id = Bundle(url: u)?.bundleIdentifier else { return }
        var l = UserDefaults.standard.stringArray(forKey: "privacy.excluded") ?? []
        if !l.contains(id) { l.append(id) }
        P.set("privacy.excluded", l, apply: false)
    }
}

// MARK: - Yardımcılar (tarayıcı listesi)

extension Prefs {
    static func systemBrowserID() -> String {
        let u = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
        return u.flatMap { Bundle(url: $0)?.bundleIdentifier } ?? "com.apple.Safari"
    }
    static func appName(_ id: String) -> String {
        guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")
    }
    static func browserName(_ id: String) -> String { appName(id) }
    static func browsers() -> [(id: String, name: String)] {
        var seen = Set<String>(), out: [(id: String, name: String)] = []
        for u in NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!) {
            guard let id = Bundle(url: u)?.bundleIdentifier, seen.insert(id).inserted else { continue }
            out.append((id, FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")))
        }
        return out.sorted { $0.name < $1.name }
    }
    /// Gönderimde kullanılacak tarayıcı: seçilen, yoksa sistem varsayılanı.
    static var browserID: String {
        let s = UserDefaults.standard.string(forKey: "ai.browser") ?? ""
        if !s.isEmpty, NSWorkspace.shared.urlForApplication(withBundleIdentifier: s) != nil { return s }
        return systemBrowserID()
    }
}

// MARK: - Pencere yöneticisi (kapanınca bellek boşalır)

@MainActor
final class WindowHost: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    func show<V: View>(title: String, size: NSSize, min: NSSize, @ViewBuilder _ content: () -> V) {
        if let w = window { w.title = title; w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = title; w.isReleasedWhenClosed = false; w.delegate = self; w.minSize = min
        w.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)   // ada panelinin (statusBar) üstünde
        w.contentView = NSHostingView(rootView: content())
        w.center(); w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        window = w
    }
    func windowWillClose(_ n: Notification) {
        window?.contentView = nil; window?.delegate = nil; window = nil   // arayüz ağacı serbest kalır
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { malloc_zone_pressure_relief(nil, 0) }   // boşalan bellek sisteme dönsün
    }
    func close() { window?.close() }
}

// MARK: - Bilgi ipucu (adanın sağındaki "i" üstüne gelince)

final class TipPanel: NSPanel { override var canBecomeKey: Bool { false } }

struct InfoTip: View {
    @ObservedObject var state: AppState
    var rows: [(String, String, String)] {
        var r: [(String, String, String)] = []
        let s = state
        if s.shows(.ai) { r.append(("sparkle", L("Yapay zekâ", "AI"), L("Açık yapay zekâ uygulamasını gösterir; tıkla, öne gelsin.", "Shows the running AI app; click to bring it forward."))) }
        if s.shows(.clip) { r.append(("doc.on.clipboard", L("Pano", "Clipboard"), L("Kopyaladıklarını listeler, arar, kalıcı saklar.", "Lists, searches and permanently saves what you copy."))) }
        if s.shows(.ask) { r.append(("bubble.left.and.text.bubble.right.fill", L("Sor", "Ask"), L("Soru yaz ya da söyle; seçtiğin yapay zekâya yapıştırılır.", "Type or dictate a question; it is pasted into your chosen AI."))) }
        if s.shows(.folder) { r.append(("folder.fill", L("Klasör", "Folder"), L("Klasör / dosya kısayolların; tıkla Finder'da açılır.", "Your folder / file shortcuts; click to open in Finder."))) }
        if s.shows(.tools) { r.append(("bolt.fill", L("Araçlar", "Tools"), L("Düz yapıştır, hızlı not, dönüştür, metin kısaltmaları.", "Plain paste, quick note, transform, text snippets."))) }
        if s.shows(.templates) { r.append(("text.quote", L("Şablonlar", "Templates"), L("Hazır prompt ve e-posta kalıpları.", "Ready-made prompt and email templates."))) }
        if s.shows(.shelf) { r.append(("tray.full.fill", L("Raf", "Shelf"), L("Dosyaları geçici park et, AirDrop ile gönder.", "Park files temporarily, send with AirDrop."))) }
        if s.shows(.magic) { r.append(("wand.and.stars", L("Sihirli araç", "Magic tool"), L("Görsel ve belgeyi küçült, dönüştür, sayfa seç.", "Shrink / convert images and documents, pick pages."))) }
        if s.shows(.cpu) || s.shows(.ram) { r.append(("cpu", "CPU / RAM", L("Kullanım yüzdesi; tıkla, en çok kullanan 5 uygulama.", "Usage %; click for the top 5 apps."))) }
        return r
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: r.0).frame(width: 18).foregroundStyle(state.theme.colors[1])
                    VStack(alignment: .leading, spacing: 0) {
                        Text(r.1).font(.system(size: 11.5, weight: .semibold))
                        Text(r.2).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Divider().overlay(.white.opacity(0.15))
            let ps = PrefStore.shared
            if ps.bool("feat.shot", true) { Text("\(DKey.load(DKey.shotKey, .ctrl).short) ×2  \(L("ekran görüntüsü", "screenshot"))").font(.system(size: 10.5)) }
            if ps.bool("feat.sel", true) { Text("\(DKey.load(DKey.selKey, .cmdR).short) ×2  \(L("seçili metin menüsü", "selected-text menu"))").font(.system(size: 10.5)) }
            if state.accel.hotkeysOn { Text("\(AccelKey.paste.display) \(L("düz yapıştır", "plain paste")) · \(AccelKey.note.display) \(L("hızlı not", "quick note"))").font(.system(size: 10.5)) }
            Text(L("Tıkla: tüm özellikler, baştan sona", "Click: every feature, start to finish")).font(.system(size: 10.5, weight: .medium)).foregroundStyle(state.theme.colors[2])
        }
        .foregroundStyle(.white).padding(12).frame(width: 300, alignment: .leading)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(state.theme.colors[0].opacity(0.6), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }
}
