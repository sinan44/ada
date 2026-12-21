import SwiftUI

enum Theme: String, CaseIterable {
    case aurora, gunbatimi, okyanus, orman, klasik
    var name: String {
        switch self {
        case .aurora: "Aurora"
        case .gunbatimi: "Gün batımı"
        case .okyanus: "Okyanus"
        case .orman: "Orman"
        case .klasik: "Klasik"
        }
    }
    var colors: [Color] {
        switch self {
        case .aurora: [Color(red: 0.55, green: 0.35, blue: 1), Color(red: 0.2, green: 0.6, blue: 1), Color(red: 0.2, green: 0.9, blue: 0.8)]
        case .gunbatimi: [Color(red: 1, green: 0.4, blue: 0.4), Color(red: 1, green: 0.6, blue: 0.2), Color(red: 1, green: 0.85, blue: 0.3)]
        case .okyanus: [Color(red: 0.1, green: 0.5, blue: 1), Color(red: 0.1, green: 0.8, blue: 0.9), Color(red: 0.5, green: 0.95, blue: 0.85)]
        case .orman: [Color(red: 0.2, green: 0.8, blue: 0.4), Color(red: 0.6, green: 0.9, blue: 0.3), Color(red: 0.95, green: 0.9, blue: 0.4)]
        case .klasik: [.white, .white.opacity(0.8), .white.opacity(0.6)]
        }
    }
}

extension Module {
    func color(_ t: Theme) -> Color {
        let c = t.colors
        switch self {
        case .claude: return c[0]
        case .music: return c[1]
        case .clipboard: return c[2]
        case .downloads: return c[1].opacity(0.85)
        case .calendar: return c[0]
        case .timer: return c[2]
        case .shelf: return c[1]
        }
    }
}

enum Geo {
    static var clipW: CGFloat = 420
    static let clipH: CGFloat = 340, clipMin: CGFloat = 420
    /// Panel açıkken ada genişliği: tüm ikonlar + dişli + eşit boşluk sığacak kadar (en az clipMin).
    static func clipWidth(_ notch: CGSize, _ count: Int, stats: Int) -> CGFloat { max(clipMin, iconsW(notch, count, stats: stats, big: true)) }
    /// İkon şeridinin sabit genişliği: hover'da ada büyür ama ikonlar aynı yerde kalır.
    static func iconsW(_ notch: CGSize, _ count: Int, stats: Int, big: Bool = false) -> CGFloat {
        let s: CGFloat = big ? 1.0 : 0.8, n = CGFloat(count)
        return max(notch.width, s * (22 * n + 43 * CGFloat(stats) + 12 * (n + (stats > 0 ? 1 : 0))) + 32 + (big ? 34 : 0))
    }
    static func size(_ m: AppState.Mode, notch: CGSize, count: Int, stats: Int, clip: Bool = false) -> CGSize {
        if clip && m == .expanded { return CGSize(width: clipWidth(notch, count, stats: stats), height: 46) }
        switch m {
        case .line: return CGSize(width: notch.width, height: 8)
        case .icons: return CGSize(width: iconsW(notch, count, stats: stats), height: 34)
        case .notify: return CGSize(width: iconsW(notch, count, stats: stats) + 20, height: 34)
        case .expanded: return CGSize(width: iconsW(notch, count, stats: stats, big: true), height: 46)
        }
    }
}

struct AdaView: View {
    @ObservedObject var state: AppState
    let notch: CGSize

    var body: some View {
        let m = state.mode
        let theme = state.theme
        let sz = Geo.size(m, notch: notch, count: state.iconCount, stats: state.statsCount, clip: state.clipOpen)
        let big = m == .expanded
        let sc: CGFloat = big ? 1.0 : 0.8
        let ic: CGFloat = 22 * sc
        VStack(spacing: 0) {
            Spacer(minLength: 0).frame(height: notch.height)
            VStack(spacing: 0) {
            ZStack(alignment: .top) {
                HStack(spacing: 12 * sc) {
                    // Her zaman duranlar: Claude (kapalıysa soluk), Pano, Sor
                    if state.shows(.ai) { aiSlot(size: ic, theme: theme)
                        .onTapGesture { Log.w("tık: Yapay zekâ"); state.openAI() } }
                    if state.shows(.clip) { modIcon(.clipboard, size: ic, theme: theme, dim: false)
                        .onTapGesture { Log.w("tık: Pano"); state.togglePanel(.clip) } }
                    if state.shows(.ask) { Image(systemName: "bubble.left.and.text.bubble.right.fill").font(.system(size: 14 * sc))
                        .foregroundStyle(.white.opacity(0.85)).frame(width: ic, height: ic)
                        .contentShape(Rectangle())
                        .onTapGesture { Log.w("tık: Sor"); state.onAsk?() } }
                    if state.shows(.folder) { Image(systemName: "folder.fill").font(.system(size: 14 * sc))
                        .foregroundStyle(theme.colors[1]).frame(width: ic, height: ic)
                        .contentShape(Rectangle())
                        .onTapGesture { Log.w("tık: Klasör"); state.togglePanel(.shortcuts) } }
                    if state.shows(.tools) { Image(systemName: "bolt.fill").font(.system(size: 14 * sc))
                        .foregroundStyle(theme.colors[2]).frame(width: ic, height: ic)
                        .contentShape(Rectangle())
                        .onTapGesture { Log.w("tık: Araçlar"); state.togglePanel(.tools) } }
                    if state.shows(.templates) { Image(systemName: "text.quote").font(.system(size: 14 * sc))
                        .foregroundStyle(theme.colors[0]).frame(width: ic, height: ic)
                        .contentShape(Rectangle())
                        .onTapGesture { Log.w("tık: Şablonlar"); state.togglePanel(.templates) } }
                    if state.shows(.shelf) { Image(systemName: "tray.full.fill").font(.system(size: 14 * sc))
                        .foregroundStyle(theme.colors[1]).frame(width: ic, height: ic)
                        .contentShape(Rectangle())
                        .onTapGesture { Log.w("tık: Raf"); state.togglePanel(.shelf) } }
                    if state.shows(.magic) { Image(systemName: "wand.and.stars").font(.system(size: 14 * sc))
                        .foregroundStyle(theme.colors[0]).frame(width: ic, height: ic)
                        .contentShape(Rectangle())
                        .onTapGesture { Log.w("tık: Sihirli araç"); state.togglePanel(.magic) } }
                    // Sadece aktifken: müzik, indirilenler
                    ForEach(state.extras, id: \.self) { m in
                        Group {
                            if m == .timer { TimerRing(p: state.pomodoro, size: ic, color: theme.colors[2]) }
                            else { modIcon(m, size: ic, theme: theme, dim: false) }
                        }.onTapGesture { Log.w("tık: \(m.label)"); state.openModule(m) }
                    }
                    StatsView(stats: state.stats, sc: sc, cpu: state.shows(.cpu), ram: state.shows(.ram))
                        .contentShape(Rectangle())
                        .onTapGesture { Log.w("tık: Kaynak"); state.togglePanel(.procs) }
                    if big {   // genişleme dişliye yer açar
Menu {
                            Toggle("Sabit açık", isOn: $state.pinned)
                            Menu("Adadaki ikonlar") {
                                ForEach(Slot.allCases, id: \.self) { Toggle($0.title, isOn: state.slotBinding($0)) }
                            }
                            Picker("Tema", selection: $state.theme) {
                                ForEach(Theme.allCases, id: \.self) { Text($0.name).tag($0) }
                            }
                            Menu("Kaynak uyarısı eşikleri") {
                                Picker("Bir uygulama işlemcinin", selection: $state.alertCPU) {
                                    ForEach([15, 25, 30, 40, 60], id: \.self) { Text("%\($0)'inden fazlasını kullanırsa").tag($0) }
                                }
                                Picker("Bir uygulama RAM'in", selection: $state.alertRAM) {
                                    ForEach([15, 25, 35, 50], id: \.self) { Text("%\($0)'inden fazlasını kullanırsa").tag($0) }
                                }
                            }
                            Divider()
                            Picker("Ekran görüntüsü hedefi", selection: $state.shotTarget) {
                                ForEach(AI.allCases, id: \.self) { Text($0.name).tag($0) }
                            }
                            Picker("Açılış: \(state.shotTarget.name)", selection: $state.shotOpen) {
                                Text("Masaüstü uygulaması").tag("app"); Text("Tarayıcı (Chrome)").tag("web")
                            }
                            Divider()
                            Button("Claude Code bağlantısını kur") { let r = HookInstaller.install(); state.toast(r.hasPrefix("!") ? String(r.dropFirst()) : r) }
                            Button("Claude Code bağlantısını kaldır") { state.toast(HookInstaller.install(remove: true)) }
                            Divider()
                            Button("Ada'dan çık") { NSApp.terminate(nil) }
                        } label: {
                            Image(systemName: "gearshape.fill").font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.75)).frame(width: 22, height: 22)
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        
                    }
                }
                .frame(height: 34)
            }
            .frame(width: sz.width, height: sz.height, alignment: .center)
            if state.clipOpen && big {
                panelContent.frame(width: Geo.clipWidth(notch, state.iconCount, stats: state.statsCount), height: Geo.clipH)
                    .transition(.opacity)
            }
            }
            .background {
                ZStack {
                    Color.black
                    LinearGradient(colors: theme.colors.map { $0.opacity(0.28) }, startPoint: .leading, endPoint: .trailing)
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: theme.colors, startPoint: .leading, endPoint: .trailing).frame(height: 2.5)
                }
            }
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: m == .line ? 6 : 16, bottomTrailingRadius: m == .line ? 6 : 16))
        }
        .overlay(alignment: .top) {
            if let r = state.requests.first {
                RequestPill(r: r, more: state.requests.count - 1, theme: theme,
                            onAnswer: { state.answer(r, allow: $0) })
                    .padding(.top, notch.height + 46 + 6)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if let a = state.hogAlert {
                HogPill(a: a, theme: theme, onAck: { state.ackHog(a) })
                    .padding(.top, notch.height + 46 + 6)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if let t = state.toastText {
                Text(t).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(Color.black, in: Capsule())
                    .overlay(Capsule().stroke(theme.colors[0].opacity(0.6), lineWidth: 1))
                    .padding(.top, state.clipOpen && big ? notch.height + 9 : notch.height + sz.height + 6)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onDrop(of: ["public.file-url"], isTargeted: nil) { p in
            // Kısayol paneli açıkken (ya da raf kapalıyken) kısayol ekler; aksi halde dosya rafına park eder.
            if state.clipOpen && state.panelKind == .magic { return state.magic.drop(p) }
            return (state.clipOpen && state.panelKind == .shortcuts) || !state.shows(.shelf) ? state.shortcuts.drop(p) : state.shelf.drop(p)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: state.hogAlert)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: state.toastText)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: m)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: state.clipOpen)
    }
}

extension AdaView {
    @ViewBuilder var panelContent: some View {
        switch state.panelKind {
        case .shortcuts: ShortcutsPanel(store: state.shortcuts)
        case .tools: AccelView(store: state.accel)
        case .templates: TemplatesPanel(store: state.clip)
        case .clip: ClipView(store: state.clip)
        case .music: MusicPanel(store: state.music)
        case .calendar: CalendarPanel(store: state.calendar)
        case .timer: TimerPanel(p: state.pomodoro)
        case .shelf: ShelfPanel(store: state.shelf)
        case .magic: MagicPanel(store: state.magic)
        case .downloads: DownloadsPanel(store: state.downloads)
        case .procs: ProcsPanel(store: state.procs)
        }
    }
    /// İlk yuva: açık olan yapay zekâ uygulamasının gerçek logosu (yoksa soluk Claude).
    @ViewBuilder
    func aiSlot(size: CGFloat, theme: Theme) -> some View {
        if let a = state.aiApp, let url = a.bundleURL {
            let img = Self.icon(url)
            Image(nsImage: img).resizable().scaledToFit().frame(width: size * 0.9, height: size * 0.9).frame(width: size, height: size).contentShape(Rectangle())
        } else {
            modIcon(.claude, size: size, theme: theme, dim: true)
        }
    }
    @MainActor static var iconCache: [URL: NSImage] = [:]
    @MainActor static func icon(_ u: URL) -> NSImage {
        if let i = iconCache[u] { return i }
        let i = NSWorkspace.shared.icon(forFile: u.path); i.size = NSSize(width: 24, height: 24); iconCache[u] = i; return i
    }
    @ViewBuilder
    func modIcon(_ mod: Module, size: CGFloat, theme: Theme, dim: Bool) -> some View {
        Group {
            if let img = mod.appIcon {
                Image(nsImage: img).resizable().scaledToFit().frame(width: size * 0.9, height: size * 0.9).frame(width: size, height: size).opacity(dim ? 0.4 : 1)
            } else {
                Image(systemName: mod.symbol).font(.system(size: size * 0.73, weight: .semibold)).frame(width: size, height: size)
                    .foregroundStyle(mod.color(theme).opacity(dim ? 0.4 : 1))
            }
        }
        .contentShape(Rectangle())
    }
}

struct StatsView: View {
    @ObservedObject var stats: SysStats
    let sc: CGFloat
    let cpu: Bool, ram: Bool
    var body: some View {
        if cpu || ram { HStack(spacing: 6) {
            if cpu { Label("\(stats.cpu)%", systemImage: "cpu").lineLimit(1).fixedSize().frame(width: 40 * sc, alignment: .leading) }
            if ram { Label("\(stats.mem)%", systemImage: "memorychip").lineLimit(1).fixedSize().frame(width: 40 * sc, alignment: .leading) }
        }
        .font(.system(size: 10 * sc, weight: .medium, design: .rounded).monospacedDigit())
        .labelStyle(CompactLabel()).frame(width: (cpu && ram ? 86 : 40) * sc, alignment: .leading)
        .foregroundStyle(.white.opacity(0.7)) }
    }
}

struct CompactLabel: LabelStyle {
    func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 2) { c.icon; c.title } }
}


/// İzin isteği hapı: adanın altında, sabit boyut (tıklama alanı AppDelegate'te aynı ölçüyle).
struct RequestPill: View {
    let r: AIRequest, more: Int, theme: Theme
    let onAnswer: (Bool) -> Void
    static let size = CGSize(width: 340, height: 96)
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(r.tool) · izin isteği\(r.title.isEmpty ? "" : ": " + r.title)").font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if more > 0 { Text("+\(more)").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6)) }
            }
            Text(r.detail.isEmpty ? " " : r.detail).font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.7))
                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Button { onAnswer(false) } label: { Text("Reddet").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).tint(.gray)
                Button { onAnswer(true) } label: { Text("İzin ver").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).tint(theme.colors[1])
            }.controlSize(.small)
        }
        .foregroundStyle(.white).padding(12)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.colors[0].opacity(0.6), lineWidth: 1))
    }
}
