import SwiftUI

enum AdaInfo {
    static let version = "1.0.1"
    static let developer = "Mehmet Sinan Şenlik"
    /// GitHub deposu yayınlanınca doldurulur (boşsa bağlantı gösterilmez).
    static let github = "https://github.com/sinan44/ada"
}

/// Ayarlar › Hakkında
struct AboutTab: View {
    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("Ada").font(.system(size: 28, weight: .semibold))
            Text(L("Sürüm ", "Version ") + AdaInfo.version).foregroundStyle(.secondary)
            Text(L("Geliştiren: ", "Developed by ") + AdaInfo.developer).font(.headline)
            if let u = URL(string: AdaInfo.github), !AdaInfo.github.isEmpty { Link("GitHub", destination: u) }
            else { Text("GitHub: " + L("yakında", "coming soon")).font(.caption).foregroundStyle(.secondary) }
            Text("© 2026 " + AdaInfo.developer).font(.caption).foregroundStyle(.secondary)
            Text(L("Tüm veri bu Mac'te kalır; otomatik güncelleme ve izinsiz indirme yoktur.", "All data stays on this Mac; no auto-update and no unrequested downloads."))
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 30)
            Spacer()
        }.frame(maxWidth: .infinity)
    }
}
