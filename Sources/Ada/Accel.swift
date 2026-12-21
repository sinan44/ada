import AppKit
import SwiftUI
import SQLite3
import Carbon

// MARK: - Görev 8: Hızlandırıcılar (metin kısaltmaları, düz yapıştırma, pano dönüştürme, hızlı not)

struct Snippet: Identifiable, Equatable { var id: Int64; var trigger: String; var body: String }
struct QuickNote: Identifiable, Equatable { var id: Int64; var text: String; var date: Date }

/// Pano dönüştürmeleri: panodaki metni değiştirir.
enum Transform: CaseIterable {
    case upper, lower, title, tidy, oneLine, jsonPretty, jsonMin, urlEnc, urlDec
    var title: String {
        switch self {
        case .upper: L("BÜYÜK HARF", "UPPERCASE"); case .lower: L("küçük harf", "lowercase"); case .title: L("Baş Harfler Büyük", "Title Case")
        case .tidy: L("Boşlukları temizle", "Trim extra spaces"); case .oneLine: L("Tek satıra indir", "Join into one line")
        case .jsonPretty: L("JSON düzenle", "Format JSON"); case .jsonMin: L("JSON sıkıştır", "Minify JSON")
        case .urlEnc: "URL kodla"; case .urlDec: L("URL çöz", "URL decode")
        }
    }
    var icon: String {
        switch self {
        case .upper: "textformat.size.larger"; case .lower: "textformat.size.smaller"; case .title: "textformat"
        case .tidy: "scissors"; case .oneLine: "arrow.right.to.line"
        case .jsonPretty: "curlybraces"; case .jsonMin: "curlybraces.square"
        case .urlEnc: "link"; case .urlDec: "link.badge.plus"
        }
    }
    func apply(_ s: String) throws -> String {
        let tr = Locale(identifier: Lang.isTR ? "tr_TR" : "en_US")
        switch self {
        case .upper: return s.uppercased(with: tr)
        case .lower: return s.lowercased(with: tr)
        case .title: return s.capitalized(with: tr)
        case .tidy:
            let lines = s.components(separatedBy: .newlines).map {
                $0.trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
            }
            var out: [String] = []
            for l in lines { if l.isEmpty, out.last?.isEmpty ?? true { continue }; out.append(l) }
            return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        case .oneLine:
            return s.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.joined(separator: " ")
        case .jsonPretty, .jsonMin:
            guard let d = s.data(using: .utf8) else { throw AccelError(L("Metin okunamadı", "Could not read the text")) }
            let o: Any
            do { o = try JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed]) }
            catch { throw AccelError(L("Geçerli JSON değil", "Not valid JSON")) }
            let opts: JSONSerialization.WritingOptions = self == .jsonPretty ? [.prettyPrinted, .sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes] : [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes]
            guard let r = try? JSONSerialization.data(withJSONObject: o, options: opts) else { throw AccelError(L("JSON yazılamadı", "Could not write JSON")) }
            return String(decoding: r, as: UTF8.self)
        case .urlEnc: return s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? s
        case .urlDec:
            guard let r = s.removingPercentEncoding else { throw AccelError(L("Geçerli URL kodu değil", "Not a valid URL-encoded string")) }
            return r
        }
    }
}
struct AccelError: Error { let msg: String; init(_ m: String) { msg = m } }

// MARK: - Depo

@MainActor
final class AccelStore: ObservableObject {
    @Published var snippets: [Snippet] = []
    @Published var notes: [QuickNote] = []
    @Published var expandOn: Bool { didSet { UserDefaults.standard.set(expandOn, forKey: "accel.expand"); onExpandChange?() } }
    @Published var trusted = AXIsProcessTrusted()
    /// Global kısayol tuşları (⌃⌥V, ⌃⌥N): varsayılan kapalı (çakışma riski).
    @Published var hotkeysOn: Bool { didSet { UserDefaults.standard.set(hotkeysOn, forKey: "accel.hotkeys"); onHotkeysChange?() } }
    var onHotkeysChange: (() -> Void)?
    var onToast: ((String) -> Void)?
    var onExpandChange: (() -> Void)?
    private let db: DB?
    let clip: ClipStore

    init(clip: ClipStore) {
        self.clip = clip
        hotkeysOn = (UserDefaults.standard.object(forKey: "accel.hotkeys") as? Bool) ?? false
        expandOn = (UserDefaults.standard.object(forKey: "accel.expand") as? Bool) ?? true
        let path = NSHomeDirectory() + "/Library/Application Support/Ada/ada.sqlite"
        db = DB(path: path)
        db?.run("CREATE TABLE IF NOT EXISTS snippets(id INTEGER PRIMARY KEY, trig TEXT, body TEXT)")
        db?.run("CREATE TABLE IF NOT EXISTS notes(id INTEGER PRIMARY KEY, text TEXT, created REAL)")
        if let db, db.rows("SELECT id FROM snippets LIMIT 1", [], { _ in 1 }).isEmpty {
            db.run("INSERT INTO snippets(trig,body) VALUES(?,?)", [";mail", "ornek@eposta.com"])
            db.run("INSERT INTO snippets(trig,body) VALUES(?,?)", [";imza", L("İyi çalışmalar,\nAd Soyad", "Best regards,\nFirst Last")])
            db.run("INSERT INTO snippets(trig,body) VALUES(?,?)", [";tarih", "{tarih}"])
        }
        reload()
    }

    func reload() {
        snippets = db?.rows("SELECT id,trig,body FROM snippets ORDER BY id") { Snippet(id: sqlite3_column_int64($0, 0), trigger: col($0, 1), body: col($0, 2)) } ?? []
        notes = db?.rows("SELECT id,text,created FROM notes ORDER BY id DESC") {
            QuickNote(id: sqlite3_column_int64($0, 0), text: col($0, 1), date: Date(timeIntervalSince1970: sqlite3_column_double($0, 2)))
        } ?? []
    }

    /// Hata mesajı döner (nil = kaydedildi).
    func saveSnippet(id: Int64?, trigger: String, body: String) -> String? {
        var t = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.hasPrefix(";") { t = ";" + t }
        guard t.count >= 3 else { return L("Kısaltma en az 2 karakter olmalı (örn. ;mail)", "Abbreviation needs at least 2 characters (e.g. ;mail)") }
        guard !t.contains(where: \.isWhitespace) else { return L("Kısaltmada boşluk olamaz", "Abbreviations cannot contain spaces") }
        guard !body.isEmpty else { return L("Genişleyecek metin boş", "The expanded text is empty") }
        for s in snippets where s.id != id {
            if s.trigger == t { return L("\(t) zaten var", "\(t) already exists") }
            if s.trigger.hasPrefix(t) || t.hasPrefix(s.trigger) { return L("\(t), \(s.trigger) ile çakışıyor (biri ötekinin başı)", "\(t) conflicts with \(s.trigger) (one is the start of the other)") }
        }
        if let id { db?.run("UPDATE snippets SET trig=?,body=? WHERE id=?", [t, body, id]) }
        else { db?.run("INSERT INTO snippets(trig,body) VALUES(?,?)", [t, body]) }
        reload(); return nil
    }
    func removeSnippet(_ s: Snippet) { db?.run("DELETE FROM snippets WHERE id=?", [s.id]); reload() }

    func addNote(_ t: String) {
        let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        db?.run("INSERT INTO notes(text,created) VALUES(?,?)", [s, Date().timeIntervalSince1970]); reload()
    }
    func removeNote(_ n: QuickNote) { db?.run("DELETE FROM notes WHERE id=?", [n.id]); reload() }

    func transformClipboard(_ t: Transform) {
        guard let s = NSPasteboard.general.string(forType: .string), !s.isEmpty else { onToast?(L("Panoda metin yok", "No text on the clipboard")); return }
        do {
            let r = try t.apply(s)
            let pb = NSPasteboard.general; pb.clearContents(); pb.setString(r, forType: .string)
            clip.syncChangeCount()
            onToast?(L("\(t.title): panoya yazıldı", "\(t.title): written to the clipboard"))
        } catch let e as AccelError { onToast?(e.msg) } catch { onToast?(L("Dönüştürülemedi", "Could not convert")) }
    }
}

// MARK: - Yapıştırma yardımcıları

@MainActor
enum Paster {
    static let tag: Int64 = 0xADA
    static func key(_ code: CGKeyCode, flags: CGEventFlags = []) {
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            e?.flags = flags; e?.setIntegerValueField(.eventSourceUserData, value: tag); e?.post(tap: .cghidEventTap)
        }
    }
    /// Fiziksel değiştirici tuşlar bırakılana kadar bekle (en çok 1,5 sn).
    static func waitModifiersUp() async {
        for _ in 0..<30 {
            if NSEvent.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
    /// Metni yalnızca düz metin olarak yapıştırır; panonun önceki içeriğini geri koyar, geçmişe kaydetmez.
    static func paste(_ text: String, clip: ClipStore) async {
        let pb = NSPasteboard.general
        let saved: [[(NSPasteboard.PasteboardType, Data)]] = (pb.pasteboardItems ?? []).map { it in
            it.types.compactMap { t in it.data(forType: t).map { (t, $0) } }
        }
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pb.writeObjects([item])
        clip.syncChangeCount()
        key(9, flags: .maskCommand)    // V
        try? await Task.sleep(for: .milliseconds(450))
        pb.clearContents()
        for it in saved {
            let n = NSPasteboardItem()
            for (t, d) in it { n.setData(d, forType: t) }
            pb.writeObjects([n])
        }
        clip.syncChangeCount()
    }
}

// MARK: - Kısaltma izleyici

@MainActor
final class Expander {
    let store: AccelStore
    private var monitors: [Any] = []
    private var buf = ""
    private var pid: pid_t = 0
    private var busy = false

    init(store: AccelStore) { self.store = store }

    func apply() {
        if store.expandOn { start() } else { stop() }
    }

    private func start() {
        guard monitors.isEmpty else { return }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown], handler: { [weak self] e in
            MainActor.assumeIsolated { self?.key(e) }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.buf = "" }
        }) { monitors.append(m) }
    }
    private func stop() { monitors.forEach { NSEvent.removeMonitor($0) }; monitors = []; buf = "" }

    private func key(_ e: NSEvent) {
        guard !busy else { return }
        if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == Paster.tag { return }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != pid { pid = front?.processIdentifier ?? 0; buf = "" }
        if !e.modifierFlags.intersection([.command, .control, .option]).isEmpty { buf = ""; return }
        switch e.keyCode {
        case 51: if !buf.isEmpty { buf.removeLast() }; return                       // geri sil
        case 36, 76, 48, 53, 115, 119, 116, 121, 123, 124, 125, 126: buf = ""; return // return/tab/esc/ok/home/end
        default: break
        }
        guard let c = e.characters, !c.isEmpty,
              c.unicodeScalars.allSatisfy({ $0.value >= 32 && !(0xF700...0xF8FF).contains($0.value) }) else { buf = ""; return }
        buf += c
        if buf.count > 40 { buf.removeFirst(buf.count - 40) }
        guard let s = store.snippets.filter({ buf.hasSuffix($0.trigger) }).max(by: { $0.trigger.count < $1.trigger.count }) else { return }
        buf = ""
        // Güvenlik: şifre alanı (güvenli giriş) ve hariç tutulan uygulamalarda asla genişletme.
        if IsSecureEventInputEnabled() || ClipStore.isExcluded(front) || Self.focusIsSecure() { return }
        guard AXIsProcessTrusted() else { store.onToast?(L("Kısaltma için Erişilebilirlik izni gerekli", "Abbreviations need the Accessibility permission")); return }
        expand(s)
    }

    static func focusIsSecure() -> Bool {
        var f: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &f) == .success,
              let f, CFGetTypeID(f) == AXUIElementGetTypeID() else { return false }
        var sub: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(f as! AXUIElement, kAXSubroleAttribute as CFString, &sub)
        return (sub as? String) == "AXSecureTextField"
    }

    static func resolve(_ body: String) -> String {
        let d = DateFormatter(); d.locale = Locale(identifier: Lang.isTR ? "tr_TR" : "en_US")
        d.dateFormat = "d MMMM yyyy"; let date = d.string(from: Date())
        d.dateFormat = "HH:mm"; let time = d.string(from: Date())
        return body.replacingOccurrences(of: "{tarih}", with: date).replacingOccurrences(of: "{saat}", with: time)
    }

    private func expand(_ s: Snippet) {
        busy = true
        let n = s.trigger.count, text = Self.resolve(s.body)
        Task {
            try? await Task.sleep(for: .milliseconds(40))
            await Paster.waitModifiersUp()
            for _ in 0..<n { Paster.key(51) }       // kısaltmayı sil
            try? await Task.sleep(for: .milliseconds(60))
            await Paster.paste(text, clip: store.clip)
            busy = false
        }
    }
}

// MARK: - Kısayol tuşları (Carbon; ek izin istemez, tuşu tüketir)

@MainActor
enum GlobalKeys {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var installed = false
    private static var refs: [EventHotKeyRef?] = []

    @discardableResult
    static func register(id: UInt32, code: UInt32, mods: UInt32, _ a: @escaping () -> Void) -> Bool {
        if !installed {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
                var hk = EventHotKeyID()
                GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &hk)
                let id = hk.id
                DispatchQueue.main.async { MainActor.assumeIsolated { GlobalKeys.actions[id]?() } }
                return noErr
            }, 1, &spec, nil, nil)
            installed = true
        }
        var ref: EventHotKeyRef?
        let st = RegisterEventHotKey(code, mods, EventHotKeyID(signature: OSType(0x41444148), id: id), GetApplicationEventTarget(), 0, &ref)
        guard st == noErr else { Log.w("kısayol kaydedilemedi id=\(id) st=\(st)"); return false }
        refs.append(ref); actions[id] = a; return true
    }
    static func unregisterAll() { refs.forEach { if let r = $0 { UnregisterEventHotKey(r) } }; refs = []; actions = [:] }
}

// MARK: - Denetleyici (düz yapıştır + hızlı not)

@MainActor
final class AccelController {
    let store: AccelStore
    let expander: Expander
    var onDone: ((String) -> Void)?
    private var panel: ShotPanel?

    init(store: AccelStore) {
        self.store = store
        expander = Expander(store: store)
        store.onExpandChange = { [weak self] in self?.expander.apply() }
        NotificationCenter.default.addObserver(forName: .adaQuickNote, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.noteToggle() }
        }
        NotificationCenter.default.addObserver(forName: .adaPlainPaste, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.plainPaste() }
        }
    }

    func start() {
        expander.apply()
        store.onHotkeysChange = { [weak self] in self?.applyKeys() }
        applyKeys()
    }

    func applyKeys() {
        GlobalKeys.unregisterAll()
        guard store.hotkeysOn else { return }
        let k1 = AccelKey.paste, k2 = AccelKey.note   // varsayılan ⌃⌥V / ⌃⌥N; Ayarlar'dan değişir
        let ok1 = GlobalKeys.register(id: k1.id, code: k1.code, mods: k1.mods) { [weak self] in self?.plainPaste() }
        let ok2 = GlobalKeys.register(id: k2.id, code: k2.code, mods: k2.mods) { [weak self] in self?.noteToggle() }
        if !ok1 || !ok2 { onDone?(L("Kısayol tuşu başka uygulamada kullanımda (\(k1.display) / \(k2.display))", "Shortcut key is used by another app (\(k1.display) / \(k2.display))")) }
    }

    func plainPaste() {
        guard AXIsProcessTrusted() else { onDone?(L("Düz yapıştırma için Erişilebilirlik izni gerekli", "Plain paste needs the Accessibility permission")); return }
        guard let s = NSPasteboard.general.string(forType: .string), !s.isEmpty else { onDone?(L("Panoda metin yok", "No text on the clipboard")); return }
        Task { await Paster.waitModifiersUp(); await Paster.paste(s, clip: store.clip) }
    }

    func noteToggle() { panel == nil ? showNote() : closeNote() }

    func showNote() {
        closeNote()
        NotificationCenter.default.post(name: .adaCloseClip, object: nil)
        let host = NSHostingView(rootView: NoteView(onSave: { [weak self] t in
            self?.store.addNote(t); self?.closeNote(); self?.onDone?(L("Not kaydedildi", "Note saved"))
        }, onClose: { [weak self] in self?.closeNote() }))
        let size = host.fittingSize
        let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens[0]
        let p = ShotPanel(contentRect: NSRect(x: s.frame.midX - size.width / 2, y: s.frame.maxY - size.height - s.safeAreaInsets.top - 50,
                                              width: size.width, height: size.height),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)   // adanın (statusBar) üstünde
        p.contentView = host
        p.onEsc = { [weak self] in self?.closeNote() }
        panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.orderFrontRegardless(); p.makeKey()
    }
    func closeNote() { panel?.orderOut(nil); panel?.contentView = nil; panel = nil }
}

extension Notification.Name {
    static let adaQuickNote = Notification.Name("ada.quickNote")
    static let adaPlainPaste = Notification.Name("ada.plainPaste")
}

struct NoteView: View {
    @State private var text = ""
    @FocusState private var focus: Bool
    let onSave: (String) -> Void
    let onClose: () -> Void
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L("Hızlı not", "Quick note")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text).font(.system(size: 12)).scrollContentBackground(.hidden).focused($focus)
                    .padding(4).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                if text.isEmpty {
                    Text(L("Notunu yaz…", "Write your note…")).font(.system(size: 12)).foregroundStyle(.secondary).padding(9).allowsHitTesting(false)
                }
            }.frame(height: 110)
            HStack {
                Text(L("Yerelde saklanır · Pano ▸ Araçlar ▸ Notlar", "Stored locally · Clipboard ▸ Tools ▸ Notes")).font(.system(size: 10)).foregroundStyle(.secondary)
                Spacer()
                Button(L("Kaydet", "Save")) { onSave(text) }.keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12).frame(width: 380)
        .background(Color.black.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, .dark)
        .onAppear { focus = true }
    }
}

// MARK: - Araçlar paneli (adadaki bağımsız Araçlar ikonu)

struct AccelView: View {
    @ObservedObject var store: AccelStore
    enum Page { case home, transform, snippets, notes }
    @State private var page: Page = .home
    @State private var adding = false
    @State private var editID: Int64?
    @State private var trig = ""
    @State private var body_ = ""
    @State private var err = ""

    var body: some View {
        VStack(spacing: 8) {
            header
            switch page {
            case .home: home
            case .transform: transforms
            case .snippets: snippets
            case .notes: notes
            }
        }
        .padding(10).foregroundStyle(.white)
        .onAppear { store.trusted = AXIsProcessTrusted(); page = .home }
        .onExitCommand { NotificationCenter.default.post(name: .adaCloseClip, object: nil) }
    }

    var header: some View {
        HStack(spacing: 6) {
            if page != .home {
                Button { page = .home; adding = false; reset() } label: { Image(systemName: "chevron.left") }.buttonStyle(.plain)
            }
            Text(page == .home ? L("Araçlar", "Tools") : page == .transform ? L("Dönüştür", "Convert") : page == .snippets ? L("Kısaltmalar", "Abbreviations") : L("Notlar", "Notes"))
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            if page == .snippets {
                Button { adding.toggle(); if !adding { reset() } } label: {
                    Image(systemName: adding ? "minus.circle.fill" : "plus.circle.fill").font(.system(size: 16))
                }.buttonStyle(.plain).help(L("Yeni kısaltma", "New abbreviation"))
            }
        }.frame(height: 22)
    }

    func big(_ title: String, _ icon: String, _ help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 22))
                Text(title).font(.system(size: 12, weight: .medium))
            }.frame(maxWidth: .infinity).frame(height: 76)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
        }.buttonStyle(.plain).help(help)
    }

    func row(_ title: String, _ detail: String, _ icon: String, _ p: Page) -> some View {
        Button { page = p } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 22).foregroundStyle(.secondary)
                Text(title).font(.system(size: 12))
                Spacer()
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(.secondary)
            }.padding(.horizontal, 10).padding(.vertical, 9)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    var home: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                big(L("Düz yapıştır", "Paste plain"), "doc.plaintext", L("Panodaki metni biçimsiz yapıştırır", "Pastes the clipboard text without formatting")) {
                    NotificationCenter.default.post(name: .adaCloseClip, object: nil)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { NotificationCenter.default.post(name: .adaPlainPaste, object: nil) }
                }
                big(L("Hızlı not", "Quick note"), "square.and.pencil", "Yeni not yaz") { NotificationCenter.default.post(name: .adaQuickNote, object: nil) }
                big(L("Dönüştür", "Convert"), "wand.and.stars", L("Panodaki metni dönüştür", "Convert the clipboard text")) { page = .transform }
            }
            row(L("Kısaltmalar", "Abbreviations"), store.expandOn ? L("\(store.snippets.count) açık", "\(store.snippets.count) on") : L("kapalı", "off"), "text.cursor", .snippets)
            row(L("Notlar", "Notes"), "\(store.notes.count)", "note.text", .notes)
            Button { NotificationCenter.default.post(name: .adaStartPomodoro, object: nil) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "timer").frame(width: 22).foregroundStyle(.secondary)
                    Text(L("Pomodoro başlat", "Start Pomodoro")).font(.system(size: 12))
                    Spacer()
                    Text(L("25 dk odak", "25 min focus")).font(.system(size: 11)).foregroundStyle(.secondary)
                }.padding(.horizontal, 10).padding(.vertical, 9)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Spacer(minLength: 0)
            Toggle(isOn: $store.hotkeysOn) {
                Text("\(L("Kısayol tuşları", "Shortcut keys")): \(AccelKey.paste.display) \(L("düz yapıştır", "plain paste")) · \(AccelKey.note.display) \(L("not", "note"))").font(.system(size: 10)).foregroundStyle(.secondary)
            }.toggleStyle(.switch).controlSize(.mini).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    var snippets: some View {
        VStack(spacing: 6) {
            Toggle(L("Yazarken kısaltmaları genişlet", "Expand abbreviations while typing"), isOn: $store.expandOn).toggleStyle(.switch).controlSize(.mini)
                .font(.system(size: 11)).frame(maxWidth: .infinity, alignment: .leading)
            if !store.trusted && store.expandOn {
                Text(L("Erişilebilirlik izni gerekli: Sistem Ayarları ▸ Gizlilik ▸ Erişilebilirlik ▸ Ada.", "Accessibility permission needed: System Settings ▸ Privacy ▸ Accessibility ▸ Ada."))
                    .font(.system(size: 10)).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
            }
            if adding {
                VStack(spacing: 5) {
                    TextField(L(";kisaltma (örn. ;mail)", ";abbrev (e.g. ;mail)"), text: $trig).textFieldStyle(.roundedBorder)
                    TextEditor(text: $body_).font(.system(size: 12)).scrollContentBackground(.hidden)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6)).frame(height: 56)
                    HStack {
                        Text(err.isEmpty ? "{tarih} ve {saat} o an doldurulur" : err)
                            .font(.system(size: 10)).foregroundStyle(err.isEmpty ? .secondary : Color.orange)
                        Spacer()
                        Button(editID == nil ? L("Kaydet", "Save") : L("Güncelle", "Update")) {
                            if let e = store.saveSnippet(id: editID, trigger: trig, body: body_) { err = e } else { reset(); adding = false }
                        }.disabled(trig.trimmingCharacters(in: .whitespaces).isEmpty || body_.isEmpty)
                    }
                }
            }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(store.snippets) { s in
                        SnippetRow(s: s, store: store) { trig = s.trigger; body_ = s.body; editID = s.id; adding = true; err = "" }
                    }
                }
            }.scrollIndicators(.never)
            Text(L("Şifre alanlarında ve hariç tutulan uygulamalarda çalışmaz.", "Does not work in password fields or excluded apps."))
                .font(.system(size: 9)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    func reset() { trig = ""; body_ = ""; editID = nil; err = "" }

    var transforms: some View {
        VStack(spacing: 6) {
            Text(L("Panodaki metin dönüşür, sonuç panoya yazılır.", "The clipboard text is converted and the result is written back to the clipboard.")).font(.system(size: 10)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(Transform.allCases, id: \.self) { t in
                        Button { store.transformClipboard(t) } label: {
                            Label(t.title, systemImage: t.icon).font(.system(size: 11)).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8).padding(.vertical, 7)
                                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }.scrollIndicators(.never)
        }
    }

    var notes: some View {
        VStack(spacing: 6) {
            Button { NotificationCenter.default.post(name: .adaQuickNote, object: nil) } label: {
                Label(L("Yeni not", "New note"), systemImage: "square.and.pencil").font(.system(size: 11)).frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).tint(.gray.opacity(0.5))
            if store.notes.isEmpty {
                Text(L("Henüz not yok.", "No notes yet.")).font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) { ForEach(store.notes) { NoteRow(n: $0, store: store) } }
                }.scrollIndicators(.never)
            }
        }
    }
}

struct SnippetRow: View {
    let s: Snippet; let store: AccelStore; let onEdit: () -> Void
    @State private var hover = false
    var body: some View {
        HStack(spacing: 8) {
            Text(s.trigger).font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(.cyan)
                .frame(minWidth: 56, alignment: .leading)
            Text(s.body.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            if hover {
                HStack(spacing: 8) {
                    Button(action: onEdit) { Image(systemName: "pencil") }.help(L("Düzenle", "Edit"))
                    Button { store.removeSnippet(s) } label: { Image(systemName: "xmark") }.help(L("Sil", "Delete"))
                }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.white.opacity(hover ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle()).onHover { hover = $0 }
    }
}

struct NoteRow: View {
    let n: QuickNote; let store: AccelStore
    @State private var hover = false
    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(n.text).font(.system(size: 12)).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                Text(n.date.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: Lang.isTR ? "tr_TR" : "en_US"))))
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            if hover {
                Button { store.removeNote(n) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).help(L("Sil", "Delete"))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.white.opacity(hover ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle()).onHover { hover = $0 }
        .onTapGesture { store.clip.copyText(n.text) }
        .help(L("Tıkla: panoya kopyala", "Click: copy to clipboard"))
    }
}
