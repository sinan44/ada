import SwiftUI

// MARK: - Sihirli araç paneli (az büyük düğme, ayrıntılar alt sayfalarda)

struct MagicPanel: View {
    @ObservedObject var store: MagicStore
    @State private var dropping = false

    var body: some View {
        VStack(spacing: 8) {
            header
            Group {
                switch store.page {
                case .pick: pick
                case .library: LibraryPage(store: store)
                case .imgConvert: ConvertPage(store: store)
                case .fromClip: fromClip
                case .fromShelf: fromShelf
                case .options: options
                case .imgCompress: ImgCompressPage(store: store)
                case .imgResize: ImgResizePage(store: store)
                case .docCompress: DocCompressPage(store: store)
                case .docSelect: SelectPage(store: store)
                case .working: working
                case .result: result
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(10).foregroundStyle(.white)
        .overlay { if dropping { RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [6])).padding(4) } }
        .onDrop(of: ["public.file-url"], isTargeted: $dropping) { store.drop($0) }
        .onDisappear { store.onPanelClose() }
        .onExitCommand { NotificationCenter.default.post(name: .adaCloseClip, object: nil) }
    }

    var title: String {
        switch store.page {
        case .pick: "Sihirli araç"; case .library: "Kütüphane"; case .imgConvert: "Dönüştür"; case .fromClip: "Panodan seç"; case .fromShelf: "Dosya rafından seç"
        case .options: "Ne yapalım?"; case .imgCompress: "Boyutu küçült"; case .imgResize: "Pikselleri değiştir"
        case .docCompress: "Sıkıştır"; case .docSelect: "Sayfaları seç"; case .working: "Çalışıyor…"
        case .result: store.resultOK ? "Hazır" : "Olmadı"
        }
    }

    var header: some View {
        HStack(spacing: 8) {
            if store.page != .pick {
                Button { store.back() } label: { Image(systemName: "chevron.left").frame(width: 22, height: 22).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            }
            Text(title).font(.system(size: 13, weight: .semibold))
            Spacer()
            if let f = store.file, store.page != .pick, store.page != .fromClip, store.page != .fromShelf {
                HStack(spacing: 5) {
                    Image(nsImage: ModIcons.file(f.path)).resizable().frame(width: 16, height: 16)
                    Text(f.lastPathComponent).font(.system(size: 11)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 150)
                    Text(MagicEngine.fmt(MagicEngine.size(f))).font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
        }.frame(height: 24)
    }

    // 1) Dosya seç
    var pick: some View {
        VStack(spacing: 8) {
            MagicBig(icon: "doc.on.clipboard", title: "Panodan seç", sub: "Pano'daki görseller ve önceki sonuçlar") { store.page = .fromClip }
            MagicBig(icon: "tray.full.fill", title: "Dosya rafından seç", sub: "Rafa bıraktığın dosyalar") { store.page = .fromShelf }
            MagicBig(icon: "folder", title: "Bilgisayardan seç…", sub: "Finder'dan bir dosya seç") { store.pickFromMac() }
            MagicBig(icon: "books.vertical", title: "Kütüphane", sub: "Oluşturduğun tüm dosyalar") { store.page = .library }
            Text("ya da dosyayı bu panele sürükle · orijinal dosya hiç değişmez")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }

    var fromClip: some View {
        let items = store.clipCandidates()
        return Group {
            if items.isEmpty {
                Text("Pano'da görsel ya da sonuç dosyası yok.\nBir görsel kopyala ya da başka yoldan dosya seç.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else {
                ScrollView { LazyVStack(spacing: 4) {
                    ForEach(items) { it in
                        let u = store.clipPath(it)
                        MagicRow(path: u.path, title: u.lastPathComponent, sub: MagicEngine.fmt(MagicEngine.size(u))) { store.choose(u) }
                    }
                } }.scrollIndicators(.never)
            }
        }
    }

    var fromShelf: some View {
        Group {
            if store.shelf?.items.isEmpty ?? true {
                Text("Dosya rafı boş.\nDosyaları adanın üstüne bırakıp rafa ekleyebilirsin.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else {
                ScrollView { LazyVStack(spacing: 4) {
                    ForEach(store.shelf?.items ?? []) { it in
                        MagicRow(path: it.url.path, title: it.url.lastPathComponent, sub: MagicEngine.fmt(MagicEngine.size(it.url))) { store.choose(it.url) }
                    }
                } }.scrollIndicators(.never)
            }
        }
    }

    // 2) Türe göre seçenekler
    var options: some View {
        let k = store.kind, f = store.file
        return VStack(spacing: 8) {
            Text(k.label).font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            if k == .image {
                MagicBig(icon: "arrow.down.right.and.arrow.up.left", title: "Boyutu küçült", sub: "MB cinsinden; kalite ya da hedef boyut") { store.page = .imgCompress }
                MagicBig(icon: "aspectratio", title: "Pikselleri değiştir", sub: "Genişlik/yükseklik; oran korunur") { store.page = .imgResize }
                MagicBig(icon: "arrow.triangle.2.circlepath", title: "Dönüştür", sub: "PNG, JPEG, HEIC, AVIF, TIFF, GIF, BMP") { store.page = .imgConvert }
            } else if k == .other {
                Spacer()
                Text("Bu dosya türü desteklenmiyor.\nDesteklenenler: görsel, PDF, Word, Excel, PowerPoint, Pages, Numbers, Keynote.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Spacer()
            } else if let f {
                let cb = MagicEngine.compressBlock(f, k), sb = MagicEngine.selectBlock(k)
                MagicBig(icon: "arrow.down.right.and.arrow.up.left", title: "Sıkıştır", sub: cb == nil ? "Dosyayı bozmadan küçült" : "Bu dosyada kullanılamıyor", disabled: cb != nil) { store.page = .docCompress }
                MagicBig(icon: "checklist", title: "Seç", sub: sb == nil ? "Sayfaları seç, PDF olarak dışa aktar" : "Bu dosyada kullanılamıyor", disabled: sb != nil) { store.openSelection() }
                if let m = cb ?? sb {
                    Text(m).font(.system(size: 10)).foregroundStyle(.orange.opacity(0.9)).frame(maxWidth: .infinity, alignment: .leading)
                        .lineLimit(4).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }

    var working: some View {
        VStack(spacing: 10) {
            Spacer()
            ProgressView().controlSize(.large).tint(.white)
            Text(store.progress).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("İptal") { store.cancel(); store.page = .options }.buttonStyle(.bordered).controlSize(.small).tint(.gray)
            Spacer()
        }
    }

    var result: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: store.resultOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 30)).foregroundStyle(store.resultOK ? .green : .orange)
            if store.resultOK {
                Text(store.resultText).font(.system(size: 15, weight: .semibold).monospacedDigit())
                if let u = store.resultURL {
                    Text("\(u.lastPathComponent)\n\(u.deletingLastPathComponent().lastPathComponent) klasörüne kaydedildi · Pano'ya eklendi")
                        .font(.system(size: 10)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            } else {
                Text(store.resultText).font(.system(size: 12)).multilineTextAlignment(.center).padding(.horizontal, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if store.resultOK { MagicSmall(title: "Finder'da göster") { store.reveal() } }
                MagicSmall(title: store.resultOK ? "Yeni işlem" : "Geri") { store.resultOK ? store.newJob() : store.back() }
            }
            Spacer()
        }
    }
}

// MARK: Parçalar

struct MagicBig: View {
    let icon: String, title: String, sub: String
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 18)).frame(width: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(sub).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 52)
            .background(.white.opacity(disabled ? 0.05 : 0.14), in: RoundedRectangle(cornerRadius: 11))
            .opacity(disabled ? 0.55 : 1)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(disabled)
    }
}

struct MagicSmall: View {
    let title: String; let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .medium)).padding(.horizontal, 14).frame(height: 30)
                .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct MagicRow: View {
    let path: String, title: String, sub: String; let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(nsImage: ModIcons.file(path)).resizable().frame(width: 26, height: 26)
                Text(title).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Text(sub).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.white.opacity(hover ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}

struct SaveRow: View {
    @ObservedObject var store: MagicStore
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "square.and.arrow.down").font(.system(size: 11))
            Text("Kütüphane:").font(.system(size: 11)).foregroundStyle(.secondary)
            Menu {
                Button("Kütüphane klasörünü değiştir…") { store.pickLibrary() }
            } label: { Text(store.saveDirName).font(.system(size: 11, weight: .medium)) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            Spacer()
        }
    }
}

struct RunButton: View {
    let title: String; var enabled = true; let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 38)
                .background(.white.opacity(enabled ? 0.9 : 0.2), in: RoundedRectangle(cornerRadius: 11))
                .foregroundStyle(.black).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!enabled)
    }
}

// MARK: Alt sayfalar

struct ImgCompressPage: View {
    @ObservedObject var store: MagicStore
    var body: some View {
        VStack(spacing: 10) {
            Picker("", selection: $store.imgMode) { Text("Kaliteye göre").tag(0); Text("Hedef boyuta göre").tag(1) }
                .pickerStyle(.segmented).labelsHidden()
            if store.imgMode == 0 {
                HStack { Text("Kalite").font(.system(size: 12)); Spacer(); Text("%\(Int(store.quality * 100))").font(.system(size: 12).monospacedDigit()) }
                Slider(value: $store.quality, in: 0.1...0.95)
                Text("Düşük kalite = daha küçük dosya. Çoğu fotoğraf için %60 iyi bir denge.").font(.system(size: 10)).foregroundStyle(.secondary)
            } else {
                HStack {
                    Text("En fazla").font(.system(size: 12))
                    Stepper(value: $store.targetMB, in: 0.1...50, step: store.targetMB < 2 ? 0.1 : 0.5) {
                        Text(String(format: "%.1f MB", store.targetMB)).font(.system(size: 13, weight: .semibold).monospacedDigit())
                    }
                    Spacer()
                }
                Text("Ada kaliteyi ve gerekirse piksel boyutunu o sınırın altına inecek şekilde ayarlar.").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Text("Sonuç JPEG olur (PNG/HEIC dahil); şeffaf alanlar beyaz olur, konum bilgisi silinir.")
                .font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            SaveRow(store: store)
            RunButton(title: "Küçült") { store.runImageCompress() }
        }
    }
}

struct ImgResizePage: View {
    @ObservedObject var store: MagicStore
    var body: some View {
        VStack(spacing: 10) {
            Text("Şimdi: \(store.origW) × \(store.origH) piksel").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                field("Genişlik", $store.wText).onChange(of: store.wText) { store.widthEdited($0) }
                Image(systemName: store.keepRatio ? "link" : "link.badge.plus").font(.system(size: 12)).foregroundStyle(.secondary)
                field("Yükseklik", $store.hText).onChange(of: store.hText) { store.heightEdited($0) }
            }
            Toggle("Oranı koru", isOn: $store.keepRatio).font(.system(size: 12)).toggleStyle(.switch).controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("JPEG/HEIC → JPEG, PNG/TIFF/GIF → PNG olarak kaydedilir.").font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            SaveRow(store: store)
            RunButton(title: "Uygula", enabled: Int(store.wText) != nil && Int(store.hText) != nil) { store.runImageResize() }
        }
    }
    func field(_ t: String, _ b: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 10)).foregroundStyle(.secondary)
            TextField("", text: b).textFieldStyle(.roundedBorder).font(.system(size: 13).monospacedDigit())
        }
    }
}

struct DocCompressPage: View {
    @ObservedObject var store: MagicStore
    var body: some View {
        let isPDF = store.kind == .pdf
        VStack(spacing: 8) {
            if isPDF {
                MagicBig(icon: "doc.text", title: "Hafif sıkıştır", sub: "Metin aynı kalır; görseller küçülür") { store.runDocCompress() }
                MagicBig(icon: "photo.stack", title: "Güçlü sıkıştır", sub: "Sayfalar görsele döner; metin seçilemez") { store.runDocCompress(strong: true) }
                Text("Hafif sıkıştırma bazı PDF'lerde (zaten sıkışık ya da yalnız metin) küçülme sağlamaz; Ada bunu açıkça söyler ve bir şey kaydetmez.")
                    .font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                MagicBig(icon: "arrow.down.right.and.arrow.up.left", title: "Sıkıştır", sub: "İçindeki büyük görseller küçülür") { store.runDocCompress() }
                Text("Belgenin metni, biçimi ve yapısı aynı kalır; yalnız içine gömülü büyük görseller yeniden sıkıştırılır. Görsel yoksa dosya küçülmez ve bir şey kaydedilmez.")
                    .font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            SaveRow(store: store)
        }
    }
}

struct SelectPage: View {
    @ObservedObject var store: MagicStore
    var body: some View {
        let n = store.pageCount, shown = store.shownPages
        VStack(spacing: 8) {
            HStack {
                Text("\(store.picked.count)/\(n) sayfa seçili").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button("Hepsi") { store.picked = Set(0..<n) }.buttonStyle(.plain).font(.system(size: 11))
                Button("Hiçbiri") { store.picked = [] }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                    ForEach(0..<shown, id: \.self) { i in
                        PageCell(store: store, index: i)
                    }
                }.padding(.vertical, 2)
            }.scrollIndicators(.never)
            SaveRow(store: store)
            RunButton(title: store.picked.isEmpty ? "Dosya oluştur" : "Dosya oluştur (\(store.picked.count) sayfa)", enabled: !store.picked.isEmpty) { store.exportSelection() }
        }
    }
}

struct PageCell: View {
    @ObservedObject var store: MagicStore
    let index: Int
    @State private var img: NSImage?
    var body: some View {
        let on = store.picked.contains(index)
        Button {
            if on { store.picked.remove(index) } else { store.picked.insert(index) }
        } label: {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let img { Image(nsImage: img).resizable().scaledToFit() }
                        else { Color.white.opacity(0.08) }
                    }
                    .frame(width: 72, height: 94)
                    .background(.white, in: RoundedRectangle(cornerRadius: 3).inset(by: 0)).opacity(img == nil ? 0.4 : 1)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(on ? Color.accentColor : .white.opacity(0.2), lineWidth: on ? 3 : 1))
                    if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, Color.accentColor).padding(3) }
                }
                Text("\(index + 1)").font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        .task { img = store.thumb(index) }
    }
}

struct ConvertPage: View {
    @ObservedObject var store: MagicStore
    var body: some View {
        let cur = MagicFormat.all.first { $0.id == store.fmtID }
        VStack(spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(MagicFormat.all) { f in
                    let ok = MagicFormat.writable(f.id), on = store.fmtID == f.id
                    Button { store.fmtID = f.id } label: {
                        Text(f.name).font(.system(size: 12, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 30)
                            .background(on ? Color.white.opacity(0.9) : .white.opacity(ok ? 0.14 : 0.05), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(on ? .black : .white).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(!ok)
                }
            }
            Text(cur?.note ?? "").font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            if cur?.lossy == true {
                HStack { Text("Kalite").font(.system(size: 12)); Spacer(); Text("%\(Int(store.fmtQuality * 100))").font(.system(size: 12).monospacedDigit()) }
                Slider(value: $store.fmtQuality, in: 0.1...1)
            }
            Text("WebP'e dönüştürme yok: macOS WebP dosyası okuyabiliyor ama yazamıyor. WebP dosyalarını diğer biçimlere çevirebilirsin.")
                .font(.system(size: 9)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            SaveRow(store: store)
            RunButton(title: "Dönüştür") { store.runImageConvert() }
        }
    }
}

struct LibraryPage: View {
    @ObservedObject var store: MagicStore
    var body: some View {
        let items = store.libraryItems()
        VStack(spacing: 6) {
            if store.libraryDir == nil {
                Spacer()
                Text("Kütüphane klasörü henüz seçilmedi.\nİlk dosyayı oluştururken sorulur; şimdi de seçebilirsin.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                MagicSmall(title: "Klasör seç…") { store.pickLibrary() }
                Spacer()
            } else if items.isEmpty {
                Spacer()
                Text("Kütüphane boş. Oluşturduğun dosyalar burada listelenir.").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView { LazyVStack(spacing: 4) { ForEach(items) { LibRow(item: $0) } } }.scrollIndicators(.never)
            }
            if store.libraryDir != nil { SaveRow(store: store) }
        }
    }
}

struct LibRow: View {
    let item: MagicStore.LibItem
    @State private var hover = false
    var body: some View {
        let u = item.id
        HStack(spacing: 8) {
            if let t = Thumb.image(u.path) { Image(nsImage: t).resizable().scaledToFill().frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 4)) }
            else { Image(nsImage: ModIcons.file(u.path)).resizable().frame(width: 28, height: 28) }
            VStack(alignment: .leading, spacing: 0) {
                Text(u.lastPathComponent).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                Text("\(MagicEngine.fmt(item.size)) · \(item.date.formatted(date: .abbreviated, time: .shortened))").font(.system(size: 9)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if hover { Button { NSWorkspace.shared.activateFileViewerSelecting([u]) } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.plain).help("Finder'da göster") }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.white.opacity(hover ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle()).onHover { hover = $0 }
        .onTapGesture { NSWorkspace.shared.open(u) }
        .onDrag { NSItemProvider(object: u as NSURL) }
    }
}
