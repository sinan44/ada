import SwiftUI
import AppKit

/// Kısayolun bulunduğu kaynak; yola bakılarak otomatik bulunur (bulut API'si yok).
struct ShortcutSource: Hashable {
    let id: String, title: String, order: Int
    static let mac = ShortcutSource(id: "mac", title: "Mac", order: 0)
    static let icloud = ShortcutSource(id: "icloud", title: "iCloud Drive", order: 1)

    static func detect(_ path: String) -> ShortcutSource {
        let home = NSHomeDirectory()
        if path.hasPrefix(home + "/Library/Mobile Documents") { return .icloud }
        let cs = home + "/Library/CloudStorage/"
        if path.hasPrefix(cs) {
            let dir = path.dropFirst(cs.count).split(separator: "/").first.map(String.init) ?? ""
            let prefix = dir.split(separator: "-").first.map(String.init) ?? dir
            switch prefix.lowercased() {
            case "googledrive": return ShortcutSource(id: "gdrive", title: "Google Drive", order: 2)
            case "onedrive": return ShortcutSource(id: "onedrive", title: "OneDrive", order: 3)
            case "dropbox": return ShortcutSource(id: "dropbox", title: "Dropbox", order: 4)
            case "box": return ShortcutSource(id: "box", title: "Box", order: 5)
            default: return ShortcutSource(id: "cloud-" + prefix.lowercased(), title: prefix.isEmpty ? "Bulut" : prefix, order: 6)
            }
        }
        // Eski tip yerel eşitleme klasörleri
        for (name, src) in [("Dropbox", ShortcutSource(id: "dropbox", title: "Dropbox", order: 4)),
                            ("Google Drive", ShortcutSource(id: "gdrive", title: "Google Drive", order: 2)),
                            ("OneDrive", ShortcutSource(id: "onedrive", title: "OneDrive", order: 3))] {
            if path == home + "/" + name || path.hasPrefix(home + "/" + name + "/") { return src }
        }
        return .mac
    }

    private var bundleIDs: [String] {
        switch id {
        case "gdrive": ["com.google.drivefs"]
        case "onedrive": ["com.microsoft.OneDrive", "com.microsoft.OneDrive-mac"]
        case "dropbox": ["com.getdropbox.dropbox"]
        case "box": ["com.box.desktop", "com.box.sync"]
        case "mac": ["com.apple.finder"]
        default: []
        }
    }
    @MainActor static var iconCache: [String: NSImage] = [:]
    /// Kaynağın gerçek logosu (kurulu uygulamasından); yoksa nil → SF Symbol.
    @MainActor var logo: NSImage? {
        if let c = Self.iconCache[id] { return c }
        for b in bundleIDs {
            if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) {
                let i = NSWorkspace.shared.icon(forFile: u.path); i.size = NSSize(width: 24, height: 24)
                Self.iconCache[id] = i; return i
            }
        }
        return nil
    }
}

struct Shortcut: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var path: String
    var bookmark: Data?
}

@MainActor
final class ShortcutStore: ObservableObject {
    @Published var items: [Shortcut] = []
    var onToast: ((String) -> Void)?
    private let file: URL = {
        let d = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/Ada", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("shortcuts.json")
    }()

    init() {
        if let d = try? Data(contentsOf: file), let a = try? JSONDecoder().decode([Shortcut].self, from: d) { items = a }
    }

    private func save() {
        do { try JSONEncoder().encode(items).write(to: file, options: .atomic) }
        catch { onToast?(L("Kısayollar kaydedilemedi: \(error.localizedDescription)", "Could not save shortcuts: \(error.localizedDescription)")); Log.w("kısayol kayıt hatası: \(error)") }
    }

    /// Yer imini çözer: taşınmış/yeniden adlandırılmışsa yolu günceller. nil → bulunamadı.
    func resolve(_ i: Int) -> URL? {
        guard items.indices.contains(i) else { return nil }
        var s = items[i]
        if let b = s.bookmark {
            var stale = false
            if let u = try? URL(resolvingBookmarkData: b, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale),
               FileManager.default.fileExists(atPath: u.path) {
                if u.path != s.path || stale {
                    s.path = u.path; s.name = Self.displayName(u)
                    if stale, let nb = try? u.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]) { s.bookmark = nb }
                    items[i] = s; save()
                }
                return u
            }
        }
        return FileManager.default.fileExists(atPath: s.path) ? URL(fileURLWithPath: s.path) : nil
    }

    /// Panel açılınca: taşınan yolları yenile.
    func refresh() { for i in items.indices { _ = resolve(i) } }

    func add(_ urls: [URL]) {
        var added = 0, dup = 0
        for u in urls where u.isFileURL {
            let p = u.standardizedFileURL.path
            if items.contains(where: { $0.path == p }) { dup += 1; continue }
            let b = try? u.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
            if b == nil { Log.w("yer imi oluşmadı: \(p)") }
            items.append(Shortcut(name: Self.displayName(u), path: p, bookmark: b)); added += 1
            Log.w("kısayol eklendi: \(p) → \(ShortcutSource.detect(p).title)")
        }
        if added > 0 { save() }
        onToast?(added > 0 ? L("\(added) kısayol eklendi", "\(added) shortcuts added") : (dup > 0 ? "Zaten ekli" : "Eklenemedi"))
    }

    /// Bulut kök klasörlerine anlamlı ad (ör. "GoogleDrive-a@b.com" → "Google Drive · a@b.com").
    static func displayName(_ u: URL) -> String {
        let p = u.path, n = u.lastPathComponent
        if p == NSHomeDirectory() + "/Library/Mobile Documents/com~apple~CloudDocs" { return "iCloud Drive" }
        if u.deletingLastPathComponent().path == NSHomeDirectory() + "/Library/CloudStorage" {
            let src = ShortcutSource.detect(p), acc = n.split(separator: "-", maxSplits: 1).dropFirst().first.map(String.init)
            return acc.map { "\(src.title) · \($0)" } ?? src.title
        }
        return n
    }

    func open(_ s: Shortcut) {
        guard let i = items.firstIndex(of: s), let u = resolve(i) else {
            onToast?(L("Bulunamadı: \(s.name) (silinmiş veya taşınmış)", "Not found: \(s.name) (deleted or moved)")); Log.w("kısayol yok: \(s.path)"); return
        }
        let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir)
        if isDir.boolValue && !NSWorkspace.shared.isFilePackage(atPath: u.path) {
            NSWorkspace.shared.open(u)        // klasör Finder'da açılır
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([u])   // dosya: Finder'da gösterilir
        }
        Log.w("kısayol açıldı: \(u.path)")
    }

    func remove(_ s: Shortcut) { items.removeAll { $0.id == s.id }; save() }

    /// Aynı grup içinde bir yukarı/aşağı.
    func move(_ s: Shortcut, up: Bool) {
        guard let i = items.firstIndex(of: s) else { return }
        let g = ShortcutSource.detect(s.path)
        let sib = items.indices.filter { ShortcutSource.detect(items[$0].path) == g }
        guard let k = sib.firstIndex(of: i) else { return }
        let t = up ? k - 1 : k + 1
        guard sib.indices.contains(t) else { return }
        items.swapAt(i, sib[t]); save()
    }

    func groups() -> [(ShortcutSource, [Shortcut])] {
        let d = Dictionary(grouping: items) { ShortcutSource.detect($0.path) }
        return d.keys.sorted { ($0.order, $0.title) < ($1.order, $1.title) }.map { ($0, d[$0]!) }
    }

    func pick() {
        let p = NSOpenPanel()
        p.canChooseFiles = true; p.canChooseDirectories = true; p.allowsMultipleSelection = true
        p.prompt = "Ekle"; p.message = L("Kısayol olarak eklenecek klasör veya dosyaları seç", "Choose folders or files to add as shortcuts")
        p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        NSApp.activate(ignoringOtherApps: true)
        p.begin { [weak self] r in
            if r == .OK { MainActor.assumeIsolated { self?.add(p.urls) } }
        }
    }

    /// Sürükle-bırak: dosya/klasör URL'lerini toplar.
    func drop(_ providers: [NSItemProvider]) -> Bool {
        let ps = providers.filter { $0.hasItemConformingToTypeIdentifier("public.file-url") }
        guard !ps.isEmpty else { return false }
        for p in ps {
            _ = p.loadObject(ofClass: URL.self) { url, err in
                DispatchQueue.main.async {
                    if let url { self.add([url]) } else { self.onToast?(L("Bırakılan öğe okunamadı", "Could not read the dropped item")); Log.w("drop hata: \(String(describing: err))") }
                }
            }
        }
        return true
    }
}

struct ShortcutsView: View {
    @ObservedObject var store: ShortcutStore

    var body: some View {
        Group {
            if store.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "folder.badge.plus").font(.system(size: 26)).foregroundStyle(.secondary)
                    Text(L("Klasör veya dosya ekle", "Add a folder or file")).font(.system(size: 12, weight: .medium))
                    Text(L("Finder'dan buraya (ya da adanın üstüne) sürükle\nveya + ile seç. Mac, iCloud, Google Drive, OneDrive,\nDropbox ve Box otomatik gruplanır.", "Drag from Finder to here (or onto the island)\nor pick with +. Mac, iCloud, Google Drive, OneDrive,\nDropbox and Box are grouped automatically."))
                        .font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(store.groups(), id: \.0) { g, list in
                            HStack(spacing: 6) {
                                SourceIcon(source: g).frame(width: 16, height: 16)
                                Text(g.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                                Text("\(list.count)").font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
                            }.padding(.top, 4).padding(.leading, 4)
                            ForEach(list) { ShortcutRow(s: $0, store: store) }
                        }
                    }
                }.scrollIndicators(.never)
            }
        }
        .onAppear { store.refresh() }
        .onDrop(of: ["public.file-url"], isTargeted: nil) { store.drop($0) }
    }
}

struct SourceIcon: View {
    let source: ShortcutSource
    var body: some View {
        if let i = source.logo { Image(nsImage: i).resizable().scaledToFit() }
        else {
            Image(systemName: source.id == "icloud" ? "icloud.fill" : (source.id == "mac" ? "desktopcomputer" : "cloud.fill"))
                .resizable().scaledToFit().padding(1)
                .foregroundStyle(source.id == "icloud" ? Color(red: 0.3, green: 0.65, blue: 1) : .white.opacity(0.8))
        }
    }
}

struct ShortcutRow: View {
    let s: Shortcut
    @ObservedObject var store: ShortcutStore
    @State private var hover = false

    var body: some View {
        let exists = FileManager.default.fileExists(atPath: s.path)
        HStack(spacing: 8) {
            Image(nsImage: Self.icon(s.path, exists)).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.name).font(.system(size: 12)).lineLimit(1)
                Text(exists ? Self.short(s.path) : L("Bulunamadı (silinmiş veya taşınmış)", "Not found (deleted or moved)"))
                    .font(.system(size: 10)).foregroundStyle(exists ? .white.opacity(0.45) : .orange).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if hover {
                HStack(spacing: 8) {
                    Button { store.move(s, up: true) } label: { Image(systemName: "chevron.up") }.help(L("Yukarı", "Up"))
                    Button { store.move(s, up: false) } label: { Image(systemName: "chevron.down") }.help(L("Aşağı", "Down"))
                    Button { store.remove(s) } label: { Image(systemName: "xmark") }.help(L("Kısayolu kaldır", "Remove shortcut"))
                }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.white.opacity(hover ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { store.open(s) }
    }

    static func short(_ p: String) -> String { p.hasPrefix(NSHomeDirectory()) ? "~" + p.dropFirst(NSHomeDirectory().count) : p }
    static func icon(_ p: String, _ exists: Bool) -> NSImage {
        exists ? NSWorkspace.shared.icon(forFile: p) : (NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil) ?? NSImage())
    }
}

/// Bağımsız kısayol paneli: başlık + ekle düğmesi + liste.
struct ShortcutsPanel: View {
    @ObservedObject var store: ShortcutStore
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L("Kısayollar", "Shortcuts")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { store.pick() } label: { Image(systemName: "plus.circle.fill").font(.system(size: 18)) }
                    .buttonStyle(.plain).help(L("Klasör veya dosya ekle (Ada yalnızca okur, değiştirmez)", "Add a folder or file (Ada only reads, never changes)"))
            }
            ShortcutsView(store: store)
        }
        .padding(10).foregroundStyle(.white)
        .onExitCommand { NotificationCenter.default.post(name: .adaCloseClip, object: nil) }
    }
}
