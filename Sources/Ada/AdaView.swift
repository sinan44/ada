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
        }
    }
}

enum Geo {
    static let clipW: CGFloat = 420, clipH: CGFloat = 340
    /// İkon şeridinin sabit genişliği: hover'da ada büyür ama ikonlar aynı yerde kalır.
    static func iconsW(_ notch: CGSize, _ count: Int) -> CGFloat { max(notch.width + 50, 260 + CGFloat(count) * 32) }
    static func size(_ m: AppState.Mode, notch: CGSize, count: Int, clip: Bool = false) -> CGSize {
        if clip && m == .expanded { return CGSize(width: clipW, height: 46) }
        switch m {
        case .line: return CGSize(width: notch.width, height: 8)
        case .icons: return CGSize(width: iconsW(notch, count), height: 34)
        case .notify: return CGSize(width: iconsW(notch, count) + 20, height: 34)
        case .expanded: return CGSize(width: iconsW(notch, count) + 40, height: 46)
        }
    }
}

struct AdaView: View {
    @ObservedObject var state: AppState
    let notch: CGSize

    var body: some View {
        let m = state.mode
        let theme = state.theme
        let sz = Geo.size(m, notch: notch, count: state.extras.count, clip: state.clipOpen)
        let big = m == .expanded
        let ic: CGFloat = 20
        VStack(spacing: 0) {
            Spacer(minLength: 0).frame(height: notch.height)
            VStack(spacing: 0) {
            ZStack(alignment: .top) {
                HStack(spacing: 12) {
                    // Her zaman duranlar: Claude (kapalıysa soluk), Pano, Sor
                    modIcon(.claude, size: ic, theme: theme, dim: !state.active.contains(.claude))
                    modIcon(.clipboard, size: ic, theme: theme, dim: false)
                        .onTapGesture { state.clipOpen.toggle() }
                    Button { state.onAsk?() } label: {
                        Image(systemName: "bubble.left.and.text.bubble.right.fill").font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.85)).frame(width: 22, height: 22)
                    }.buttonStyle(.plain).tip("Sor: soruyu yaz veya dikte et, sonra Claude · ChatGPT · Gemini seç")
                    // Sadece aktifken: müzik, indirilenler
                    ForEach(state.extras, id: \.self) { modIcon($0, size: ic, theme: theme, dim: false) }
                    StatsView(stats: state.stats, big: big)
                }
                .frame(height: 34)
            }
            .frame(width: sz.width, height: sz.height, alignment: .top)
            .overlay(alignment: .topTrailing) {
Menu {
                            Toggle("Sabit açık", isOn: $state.pinned)
                            Picker("Tema", selection: $state.theme) {
                                ForEach(Theme.allCases, id: \.self) { Text($0.name).tag($0) }
                            }
                            Divider()
                            Picker("Ekran görüntüsü hedefi", selection: $state.shotTarget) {
                                ForEach(AI.allCases, id: \.self) { Text($0.name).tag($0) }
                            }
                            Picker("Açılış: \(state.shotTarget.name)", selection: $state.shotOpen) {
                                Text("Masaüstü uygulaması").tag("app"); Text("Tarayıcı (Chrome)").tag("web")
                            }
                            Divider()
                            Button("Ada'dan çık") { NSApp.terminate(nil) }
                        } label: {
                            Image(systemName: "gearshape.fill").font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .opacity(big && (state.hovering || state.clipOpen) ? 1 : 0).allowsHitTesting(big)   // yalnızca fare adanın üstündeyken görünür
                        .tip("Ayarlar")
                .frame(height: 34).padding(.trailing, 12)
            }
            if state.clipOpen && big {
                ClipView(store: state.clip).frame(width: Geo.clipW, height: Geo.clipH)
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
            if let t = state.toastText {
                Text(t).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(Color.black, in: Capsule())
                    .overlay(Capsule().stroke(theme.colors[0].opacity(0.6), lineWidth: 1))
                    .padding(.top, state.clipOpen && big ? notch.height + 9 : notch.height + sz.height + 6)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .overlay {
            GeometryReader { g in
                if state.toastText == nil, let t = state.tip, let f = state.tipFrames[t] {
                    Text(t).font(.system(size: 11, weight: .medium)).foregroundStyle(.white).fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.black, in: Capsule())
                        .overlay(Capsule().stroke(theme.colors[0].opacity(0.5), lineWidth: 1))
                        .position(x: min(max(f.midX, 90), g.size.width - 90), y: notch.height + sz.height + 18)
                        .allowsHitTesting(false)
                }
            }
        }
        .coordinateSpace(name: "ada")
        .onPreferenceChange(TipKey.self) { state.tipFrames = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: state.toastText)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: m)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: state.clipOpen)
    }
}

extension AdaView {
    @ViewBuilder
    func modIcon(_ mod: Module, size: CGFloat, theme: Theme, dim: Bool) -> some View {
        Group {
            if let img = mod.appIcon {
                Image(nsImage: img).resizable().scaledToFit().frame(width: 20, height: 20).frame(width: 22, height: 22).opacity(dim ? 0.4 : 1)
            } else {
                Image(systemName: mod.symbol).font(.system(size: 16, weight: .semibold)).frame(width: 22, height: 22)
                    .foregroundStyle(mod.color(theme).opacity(dim ? 0.4 : 1))
            }
        }
        .tip(mod.label)
        .contentShape(Rectangle())
    }
}

struct StatsView: View {
    @ObservedObject var stats: SysStats
    let big: Bool
    var body: some View {
        HStack(spacing: 6) {
            Label("\(stats.cpu)%", systemImage: "cpu")
            Label("\(stats.mem)%", systemImage: "memorychip")
        }
        .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
        .labelStyle(CompactLabel()).frame(width: 78, alignment: .leading)
        .foregroundStyle(.white.opacity(0.7))
        .tip(String(format: "RAM: %.1f / %.0f GB (%%%d) · CPU: %%%d", stats.usedGB, stats.totalGB, stats.mem, stats.cpu).replacingOccurrences(of: ".", with: ","))
    }
}

struct CompactLabel: LabelStyle {
    func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 2) { c.icon; c.title } }
}

struct TipKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
}

extension View {
    /// Kendi ipucu: sistem .help yerine; fare konumu AppDelegate'te kare listesiyle eşleştirilir.
    func tip(_ text: String) -> some View {
        background(GeometryReader { g in Color.clear.preference(key: TipKey.self, value: [text: g.frame(in: .named("ada"))]) })
    }
}
