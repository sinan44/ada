import SwiftUI
import ImageIO

enum ClipTab: String, CaseIterable {
    case session = "Bu oturum", persistent = "Kalıcı"
    var label: String { self == .session ? L("Bu oturum", "Session") : L("Kalıcı", "Permanent") }
}

struct ClipView: View {
    @ObservedObject var store: ClipStore
    @State private var tab: ClipTab = .session
    @FocusState private var searchFocus: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Picker("", selection: $tab) {
                    ForEach(ClipTab.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 12))
                TextField(L("Ara (görsellerdeki yazı dahil)", "Search (including text in images)"), text: $store.query)
                    .textFieldStyle(.plain).font(.system(size: 12)).focused($searchFocus)
                if !store.query.isEmpty {
                    Button { store.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
                if tab == .session {
                    Button { store.clearSession() } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help(L("Oturum geçmişini temizle", "Clear session history"))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))

            ZStack(alignment: .bottom) {
                content
                if let f = store.flash {
                    Text(f).font(.system(size: 11, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 4)
                        .background(.white.opacity(0.18), in: Capsule()).transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: store.flash)
        }
        .padding(10)
        .foregroundStyle(.white)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { searchFocus = true } }
        .onChange(of: tab) { _ in if tab == .persistent { store.reloadPersistent() } }
        .onExitCommand { NotificationCenter.default.post(name: .adaCloseClip, object: nil) }
    }

    @ViewBuilder var content: some View {
        switch tab {
        case .session: itemList(store.filteredSession(), persistentTab: false)
        case .persistent:
            VStack(spacing: 6) {
                GroupBar(store: store)
                itemList(store.persistent, persistentTab: true)
            }
        }
    }

    func itemList(_ items: [ClipItem], persistentTab: Bool) -> some View {
        Group {
            if items.isEmpty {
                Text(persistentTab ? (store.selectedGroup != nil || !store.query.isEmpty) ? L("Burada öğe yok.", "No items here.") : L("Kalıcı hafızada öğe yok.\nBu oturum sekmesinde 📌 ile ekle.", "No items in permanent memory.\nAdd with 📌 in the Session tab.") : L("Henüz kopyalanan bir şey yok.", "Nothing copied yet."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(items) { ClipRow(item: $0, store: store, persistentTab: persistentTab) }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }
}

extension Notification.Name { static let adaTplReset = Notification.Name("ada.tplReset")
    static let adaCloseClip = Notification.Name("ada.closeClip") }

struct ClipRow: View {
    let item: ClipItem
    let store: ClipStore
    let persistentTab: Bool
    @State private var hover = false
    @State private var renaming = false
    @State private var newName = ""
    @FocusState private var nameFocus: Bool

    var body: some View {
        HStack(spacing: 8) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                if renaming {
                    TextField(L("Ad (boş = otomatik)", "Name (empty = automatic)"), text: $newName).textFieldStyle(.roundedBorder).font(.system(size: 12))
                        .focused($nameFocus)
                        .onSubmit { store.rename(item, to: newName); renaming = false }
                        .onExitCommand { renaming = false }
                } else {
                    Text(title).font(.system(size: 12, weight: item.name.isEmpty ? .regular : .medium)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                }
                Text(meta).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            if hover || (item.persistent && !persistentTab) {
                HStack(spacing: 8) {
                    if hover {
                        Button { PreviewHub.shared.hover(item, on: false); AskHub.open?(item) } label: {
                            Image(systemName: "bubble.left.and.text.bubble.right")
                        }.help(L("Sor: bu öğeyle bir yapay zekâya soru sor", "Ask: ask an AI about this item"))
                    }
                    if !persistentTab {
                        Button { store.persist(item) } label: {
                            Image(systemName: item.persistent ? "pin.fill" : "pin")
                        }.help(item.persistent ? L("Kalıcıda", "Already permanent") : L("Kalıcı hafızaya al", "Save to permanent memory")).disabled(item.persistent)
                    }
                    if hover && persistentTab {
                        Button { newName = item.name; renaming = true; nameFocus = true } label: { Image(systemName: "pencil") }
                            .help(L("Yeniden adlandır", "Rename"))
                    }
                    if hover {
                        Button { persistentTab ? store.removePersistent(item) : store.removeSession(item) } label: {
                            Image(systemName: "xmark")
                        }.help(L("Sil", "Delete"))
                    }
                }
                .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.white.opacity(hover ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onHover { hover = $0; PreviewHub.shared.hover(item, on: $0) }
        .onDisappear { PreviewHub.shared.hover(item, on: false) }
        .onTapGesture { PreviewHub.shared.hover(item, on: false); store.copy(item) }
        .onDrag { provider }
        .contextMenu {
            if persistentTab, let d = item.dbID {
                Button(L("Yeniden adlandır", "Rename")) { newName = item.name; renaming = true; DispatchQueue.main.async { nameFocus = true } }
                Menu(L("Gruba taşı", "Move to group")) {
                    ForEach(store.groups) { g in Button(g.name) { store.move(dbID: d, toGroup: g.id) }.disabled(item.groupID == g.id) }
                    if item.groupID != 0 { Divider(); Button(L("Gruptan çıkar", "Remove from group")) { store.move(dbID: d, toGroup: 0) } }
                }.disabled(store.groups.isEmpty)
                Divider()
                Button(L("Sil", "Delete")) { store.removePersistent(item) }
            }
        }
    }

    @ViewBuilder var leading: some View {
        switch item.kind {
        case .image:
            if let p = item.imagePath, let img = Thumb.image(p) {
                Image(nsImage: img).resizable().scaledToFill().frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            } else { Image(systemName: "photo").frame(width: 34, height: 34) }
        case .link: Image(systemName: "link").font(.system(size: 14)).foregroundStyle(.cyan).frame(width: 34, height: 34)
        case .text: Image(systemName: "text.alignleft").font(.system(size: 14)).foregroundStyle(.secondary).frame(width: 34, height: 34)
        case .file: Image(nsImage: ModIcons.file(item.text)).resizable().frame(width: 28, height: 28).frame(width: 34, height: 34)
        }
    }

    var title: String {
        if !item.name.isEmpty { return item.name }
        switch item.kind {
        case .image: return imageTitle
        case .file: return URL(fileURLWithPath: item.text).lastPathComponent
        default: return item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    var imageTitle: String {
        let words = item.ocr.split(whereSeparator: { $0.isWhitespace }).prefix(6).joined(separator: " ")
        if !words.isEmpty { return words }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        let t = f.string(from: item.date)
        let src = item.source
        if src.isEmpty { return L("Görsel", "Image") + " · \(t)" }
        if src == "Ekran görüntüsü" { return L("Ekran görüntüsü", "Screenshot") + " · \(t)" }
        if !Lang.isTR { return "Image from \(src) · \(t)" }
        // Türkçe ek uyumu: -den/-dan/-ten/-tan
        let low = src.lowercased()
        let back = Set("aıou"), front = Set("eiöü")
        let v = low.last(where: { back.contains($0) || front.contains($0) }) ?? "e"
        let hard = "çfhkpsşt".contains(low.last ?? "a")
        let ek = (hard ? "t" : "d") + (back.contains(v) ? "an" : "en")
        return "\(src)'\(ek) görsel · \(t)"
    }

    var meta: String {
        let f = RelativeDateTimeFormatter(); f.unitsStyle = .short; f.locale = Locale(identifier: Lang.isTR ? "tr_TR" : "en_US")
        return [item.source, f.localizedString(for: item.date, relativeTo: Date())].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var provider: NSItemProvider {
        switch item.kind {
        case .image:
            if let p = item.imagePath, let pr = NSItemProvider(contentsOf: URL(fileURLWithPath: p)) { return tagged(pr) }
            return NSItemProvider()
        case .link:
            if let u = URL(string: item.text) { return tagged(NSItemProvider(object: u as NSURL)) }
            return tagged(NSItemProvider(object: item.text as NSString))
        case .text: return tagged(NSItemProvider(object: item.text as NSString))
        case .file:
            if let pr = NSItemProvider(contentsOf: URL(fileURLWithPath: item.text)) { return tagged(pr) }
            return NSItemProvider()
        }
    }

    /// Kalıcı sekmesinde satır, grup çipine bırakılabilsin diye kimliğini de taşır.
    func tagged(_ p: NSItemProvider) -> NSItemProvider {
        if persistentTab, let d = item.dbID {
            p.registerDataRepresentation(forTypeIdentifier: "com.ada.clipid", visibility: .ownProcess) { c in c(Data("\(d)".utf8), nil); return nil }
        }
        return p
    }
}

struct TemplatesView: View {
    @ObservedObject var store: ClipStore
    @Binding var adding: Bool
    @State private var title = ""
    @State private var body_ = ""
    @State private var cat = "prompt"
    @State private var editID: Int64?

    var shown: [Template] {
        let q = store.query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? store.templates : store.templates.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.body.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            if adding {
                VStack(spacing: 5) {
                    HStack {
                        TextField(L("Başlık", "Title"), text: $title).textFieldStyle(.roundedBorder)
                        Picker("", selection: $cat) { Text("Prompt").tag("prompt"); Text(L("E-posta", "Email")).tag("eposta") }
                            .labelsHidden().frame(width: 90)
                    }
                    TextEditor(text: $body_).font(.system(size: 12)).scrollContentBackground(.hidden)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6)).frame(height: 70)
                    Button(editID == nil ? L("Kaydet", "Save") : L("Güncelle", "Update")) {
                        if let id = editID { store.updateTemplate(Template(id: id, title: title, body: body_, cat: cat)) }
                        else { store.addTemplate(title: title, body: body_, cat: cat) }
                        title = ""; body_ = ""; editID = nil; adding = false
                    }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || body_.isEmpty)
                }
            }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(shown) { t in TemplateRow(t: t, store: store) {
                        title = t.title; body_ = t.body; cat = t.cat; editID = t.id; adding = true
                    } }
                }
            }.scrollIndicators(.never)
        }
        .onReceive(NotificationCenter.default.publisher(for: .adaTplReset)) { _ in editID = nil; title = ""; body_ = "" }
    }
}

struct TemplateRow: View {
    let t: Template
    let store: ClipStore
    let onEdit: () -> Void
    @State private var hover = false
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: t.cat == "eposta" ? "envelope" : "sparkles")
                .font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.title).font(.system(size: 12, weight: .medium))
                Text(t.body.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 10))
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if hover {
                HStack(spacing: 8) {
                    Button(action: onEdit) { Image(systemName: "pencil") }.help(L("Düzenle", "Edit"))
                    Button { store.removeTemplate(t) } label: { Image(systemName: "xmark") }.help(L("Sil", "Delete"))
                }
                .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.white.opacity(hover ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { store.copyText(t.body) }
        .onDrag { NSItemProvider(object: t.body as NSString) }
    }
}

// MARK: - Büyük önizleme (0,7 sn bekleyince; yalnızca açıkken bellekte)

@MainActor
final class PreviewHub {
    static let shared = PreviewHub()
    private var task: Task<Void, Never>?
    private var panel: NSPanel?

    func hover(_ item: ClipItem, on: Bool) {
        task?.cancel(); task = nil
        if !on { hide(); return }
        task = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { self.show(item) }
        }
    }

    func hide() {
        panel?.orderOut(nil); panel?.contentView = nil; panel = nil
    }

    private func show(_ item: ClipItem) {
        hide()
        let view: AnyView
        var size = CGSize(width: 440, height: 300)
        switch item.kind {
        case .image:
            guard let p = item.imagePath, let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1000] as CFDictionary) else { return }
            let w = CGFloat(cg.width) / 2, h = CGFloat(cg.height) / 2
            let k = min(1, 560 / w, 460 / h)
            size = CGSize(width: max(120, w * k) + 16, height: max(80, h * k) + 16)
            view = AnyView(Image(nsImage: NSImage(cgImage: cg, size: NSSize(width: w, height: h))).resizable().scaledToFit().padding(8))
        default:
            let t = String(item.text.prefix(4000))
            view = AnyView(ScrollView { Text(t).font(.system(size: 12)).textSelection(.disabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(10) })
            size = CGSize(width: 440, height: min(380, max(90, CGFloat(t.count) / 55 * 16 + 40)))
        }
        let host = NSHostingView(rootView: view.foregroundStyle(.white).frame(width: size.width, height: size.height)
            .background(Color.black.opacity(0.95)).clipShape(RoundedRectangle(cornerRadius: 12)))
        let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens[0]
        let x = s.frame.midX + Geo.clipW / 2 + 14
        let top = s.frame.maxY - s.safeAreaInsets.top - 46
        var f = NSRect(x: x, y: top - size.height, width: size.width, height: size.height)
        if f.maxX > s.frame.maxX - 8 { f.origin.x = s.frame.midX - Geo.clipW / 2 - 14 - size.width }   // sağa sığmazsa sola
        let p = NSPanel(contentRect: f, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.level = .statusBar
        p.ignoresMouseEvents = true
        p.contentView = host
        p.orderFrontRegardless()
        panel = p
    }
}


// MARK: - Kalıcı sekmesi grup seçici

struct GroupBar: View {
    @ObservedObject var store: ClipStore
    @State private var adding = false
    @State private var text = ""
    @State private var editing: Int64?
    @FocusState private var focus: Bool

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 5) {
                chip(L("Tümü", "All"), selected: store.selectedGroup == nil) { store.selectedGroup = nil }
                    .onDrop(of: ["com.ada.clipid"], isTargeted: nil) { drop($0, 0) }   // Tümü'ne bırak = gruptan çıkar
                ForEach(store.groups) { g in
                    if editing == g.id {
                        field { store.renameGroup(g, to: text); editing = nil }
                    } else {
                        chip(g.name, selected: store.selectedGroup == g.id) { store.selectedGroup = g.id }
                            .onDrop(of: ["com.ada.clipid"], isTargeted: nil) { drop($0, g.id) }
                            .contextMenu {
                                Button(L("Yeniden adlandır", "Rename")) { text = g.name; editing = g.id; DispatchQueue.main.async { focus = true } }
                                Button(L("Grubu sil (öğeler kalır)", "Delete group (items stay)")) { store.removeGroup(g) }
                            }
                    }
                }
                if adding { field { store.addGroup(text); adding = false; text = "" } }
                else {
                    Button { text = ""; adding = true; DispatchQueue.main.async { focus = true } } label: {
                        Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).padding(.horizontal, 7).padding(.vertical, 4)
                            .background(.white.opacity(0.08), in: Capsule())
                    }.buttonStyle(.plain).help(L("Yeni grup", "New group"))
                }
            }
        }.scrollIndicators(.never).frame(height: 24)
    }

    func chip(_ t: String, selected: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(t).font(.system(size: 11, weight: selected ? .semibold : .regular)).lineLimit(1)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(.white.opacity(selected ? 0.24 : 0.08), in: Capsule())
        }.buttonStyle(.plain)
    }

    func field(_ commit: @escaping () -> Void) -> some View {
        TextField(L("Grup adı", "Group name"), text: $text).textFieldStyle(.roundedBorder).font(.system(size: 11)).frame(width: 100)
            .focused($focus).onSubmit(commit)
            .onExitCommand { adding = false; editing = nil }
    }

    func drop(_ providers: [NSItemProvider], _ g: Int64) -> Bool {
        guard let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier("com.ada.clipid") }) else { return false }
        p.loadDataRepresentation(forTypeIdentifier: "com.ada.clipid") { d, _ in
            guard let d, let id = Int64(String(decoding: d, as: UTF8.self)) else { return }
            DispatchQueue.main.async { store.move(dbID: id, toGroup: g) }
        }
        return true
    }
}


// MARK: - Şablonlar paneli (adadaki bağımsız Şablonlar ikonu)

struct TemplatesPanel: View {
    @ObservedObject var store: ClipStore
    @State private var adding = false
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L("Şablonlar", "Templates")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { adding.toggle(); if !adding { NotificationCenter.default.post(name: .adaTplReset, object: nil) } } label: {
                    Image(systemName: adding ? "minus.circle.fill" : "plus.circle.fill").font(.system(size: 18))
                }.buttonStyle(.plain).help(L("Yeni şablon ekle", "Add new template"))
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 12))
                TextField(L("Şablon ara", "Search templates"), text: $store.query).textFieldStyle(.plain).font(.system(size: 12))
                if !store.query.isEmpty {
                    Button { store.query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            TemplatesView(store: store, adding: $adding)
        }
        .padding(10).foregroundStyle(.white)
        .onAppear { store.query = "" }
        .onExitCommand { NotificationCenter.default.post(name: .adaCloseClip, object: nil) }
    }
}
