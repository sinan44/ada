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
    static func iconsW(_ notch: CGSize, _ count: Int, big: Bool = false) -> CGFloat {
        let s: CGFloat = big ? 1.0 : 0.8, e = CGFloat(count)
        return max(notch.width, s * (22 * (3 + e) + 86 + 12 * (3 + e)) + 32)
    }
    static func size(_ m: AppState.Mode, notch: CGSize, count: Int, clip: Bool = false) -> CGSize {
        if clip && m == .expanded { return CGSize(width: clipW, height: 46) }
        switch m {
        case .line: return CGSize(width: notch.width, height: 8)
        case .icons: return CGSize(width: iconsW(notch, count), height: 34)
        case .notify: return CGSize(width: iconsW(notch, count) + 20, height: 34)
        case .expanded: return CGSize(width: iconsW(notch, count, big: true) + 48, height: 46)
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
        let sc: CGFloat = big ? 1.0 : 0.8
        let ic: CGFloat = 22 * sc
        VStack(spacing: 0) {
            Spacer(minLength: 0).frame(height: notch.height)
            VStack(spacing: 0) {
            ZStack(alignment: .top) {
                HStack(spacing: 12 * sc) {
                    // Her zaman duranlar: Claude (kapalıysa soluk), Pano, Sor
                    modIcon(.claude, size: ic, theme: theme, dim: !state.active.contains(.claude))
                    modIcon(.clipboard, size: ic, theme: theme, dim: false)
                        .onTapGesture { state.clipOpen.toggle() }
                    Button { state.onAsk?() } label: {
                        Image(systemName: "bubble.left.and.text.bubble.right.fill").font(.system(size: 14 * sc))
                            .foregroundStyle(.white.opacity(0.85)).frame(width: ic, height: ic)
                    }.buttonStyle(.plain)
                    // Sadece aktifken: müzik, indirilenler
                    ForEach(state.extras, id: \.self) { modIcon($0, size: ic, theme: theme, dim: false) }
                    StatsView(stats: state.stats, sc: sc)
                }
                .frame(height: 34)
            }
            .frame(width: sz.width, height: sz.height, alignment: .top)
            .overlay(alignment: .topTrailing) {
                if big {   // genişleme dişliye yer açar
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
                        
                        .frame(height: 34).padding(.trailing, 9)
                }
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
    var body: some View {
        HStack(spacing: 6) {
            Label("\(stats.cpu)%", systemImage: "cpu").lineLimit(1).fixedSize().frame(width: 40 * sc, alignment: .leading)
            Label("\(stats.mem)%", systemImage: "memorychip").lineLimit(1).fixedSize().frame(width: 40 * sc, alignment: .leading)
        }
        .font(.system(size: 10 * sc, weight: .medium, design: .rounded).monospacedDigit())
        .labelStyle(CompactLabel()).frame(width: 86 * sc, alignment: .leading)
        .foregroundStyle(.white.opacity(0.7))
    }
}

struct CompactLabel: LabelStyle {
    func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 2) { c.icon; c.title } }
}
