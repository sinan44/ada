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
        case .pick: L("Sihirli araç", "Magic tool"); case .library: L("Kütüphane", "Library"); case .imgConvert: L("Dönüştür", "Convert"); case .fromClip: L("Panodan seç", "Choose from clipboard"); case .fromShelf: L("Dosya rafından seç", "Choose from file shelf")
        case .options: L("Ne yapalım?", "What shall we do?"); case .imgCompress: L("Boyutu küçült", "Reduce file size"); case .imgResize: L("Pikselleri değiştir", "Change pixel size")
        case .docCompress: L("Sıkıştır", "Compress"); case .docSelect: L("Sayfaları seç", "Select pages"); case .working: L("Çalışıyor…", "Working…")
        case .result: store.resultOK ? L("Hazır", "Ready") : L("Olmadı", "Failed")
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
            MagicBig(icon: "doc.on.clipboard", title: L("Panodan seç", "Choose from clipboard"), sub: L("Pano'daki görseller ve önceki sonuçlar", "Images and earlier results from the clipboard")) { store.page = .fromClip }
            MagicBig(icon: "tray.full.fill", title: L("Dosya rafından seç", "Choose from file shelf"), sub: L("Rafa bıraktığın dosyalar", "Files you dropped on the shelf")) { store.page = .fromShelf }
            MagicBig(icon: "folder", title: L("Bilgisayardan seç…", "Choose from this Mac…"), sub: L("Finder'dan bir dosya seç", "Pick a file in Finder")) { store.pickFromMac() }
            MagicBig(icon: "books.vertical", title: L("Kütüphane", "Library"), sub: L("Oluşturduğun tüm dosyalar", "All files you have created")) { store.page = .library }
            Text(L("ya da dosyayı bu panele sürükle · orijinal dosya hiç değişmez", "or drop a file on this panel · the original is never changed"))
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }

    var fromClip: some View {
        let items = store.clipCandidates()
        return Group {
            if items.isEmpty {
                Text(L("Pano'da görsel ya da sonuç dosyası yok.\nBir görsel kopyala ya da başka yoldan dosya seç.", "No image or result file on the clipboard.\nCopy an image or pick a file another way."))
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
                Text(L("Dosya rafı boş.\nDosyaları adanın üstüne bırakıp rafa ekleyebilirsin.", "The file shelf is empty.\nDrop files on the island to add them to the shelf."))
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
                MagicBig(icon: "arrow.down.right.and.arrow.up.left", title: L("Boyutu küçült", "Reduce file size"), sub: "MB cinsinden; kalite ya da hedef boyut") { store.page = .imgCompress }
                MagicBig(icon: "aspectratio", title: L("Pikselleri değiştir", "Change pixel size"), sub: L("Genişlik/yükseklik; oran korunur", "Width/height; ratio is kept")) { store.page = .imgResize }
                MagicBig(icon: "arrow.triangle.2.circlepath", title: L("Dönüştür", "Convert"), sub: "PNG, JPEG, HEIC, AVIF, TIFF, GIF, BMP") { store.page = .imgConvert }
            } else if k == .other {
                Spacer()
                Text(L("Bu dosya türü desteklenmiyor.\nDesteklenenler: görsel, PDF, Word, Excel, PowerPoint, Pages, Numbers, Keynote.", "This file type is not supported.\nSupported: images, PDF, Word, Excel, PowerPoint, Pages, Numbers, Keynote."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Spacer()
            } else if let f {
                let cb = MagicEngine.compressBlock(f, k), sb = MagicEngine.selectBlock(k)
                MagicBig(icon: "arrow.down.right.and.arrow.up.left", title: L("Sıkıştır", "Compress"), sub: cb == nil ? L("Dosyayı bozmadan küçült", "Shrink the file without breaking it") : L("Bu dosyada kullanılamıyor", "Not available for this file"), disabled: cb != nil) { store.page = .docCompress }
                MagicBig(icon: "checklist", title: L("Seç", "Choose"), sub: sb == nil ? L("Sayfaları seç, PDF olarak dışa aktar", "Select pages, export as PDF") : L("Bu dosyada kullanılamıyor", "Not available for this file"), disabled: sb != nil) { store.openSelection() }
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
            Button(L("İptal", "Cancel")) { store.cancel(); store.page = .options }.buttonStyle(.bordered).controlSize(.small).tint(.gray)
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
                    Text(L("\(u.lastPathComponent)\n\(u.deletingLastPathComponent().lastPathComponent) klasörüne kaydedildi · Pano'ya eklendi", "\(u.lastPathComponent)\nSaved to \(u.deletingLastPathComponent().lastPathComponent) · Added to the clipboard"))
                        .font(.system(size: 10)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            } else {
                Text(store.resultText).font(.system(size: 12)).multilineTextAlignment(.center).padding(.horizontal, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if store.resultOK { MagicSmall(title: L("Finder'da göster", "Show in Finder")) { store.reveal() } }
                MagicSmall(title: store.resultOK ? L("Yeni işlem", "New job") : "Geri") { store.resultOK ? store.newJob() : store.back() }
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
            Text(L("Kütüphane:", "Library:")).font(.system(size: 11)).foregroundStyle(.secondary)
            Menu {
                Button(L("Kütüphane klasörünü değiştir…", "Change library folder…")) { store.pickLibrary() }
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
            Picker("", selection: $store.imgMode) { Text(L("Kaliteye göre", "By quality")).tag(0); Text(L("Hedef boyuta göre", "By target size")).tag(1) }
                .pickerStyle(.segmented).labelsHidden()
            if store.imgMode == 0 {
                HStack { Text(L("Kalite", "Quality")).font(.system(size: 12)); Spacer(); Text("%\(Int(store.quality * 100))").font(.system(size: 12).monospacedDigit()) }
                Slider(value: $store.quality, in: 0.1...0.95)
                Text(L("Düşük kalite = daha küçük dosya. Çoğu fotoğraf için %60 iyi bir denge.", "Lower quality = smaller file. 60% is a good balance for most photos.")).font(.system(size: 10)).foregroundStyle(.secondary)
            } else {
                HStack {
                    Text(L("En fazla", "At most")).font(.system(size: 12))
                    Stepper(value: $store.targetMB, in: 0.1...50, step: store.targetMB < 2 ? 0.1 : 0.5) {
                        Text(String(format: "%.1f MB", store.targetMB)).font(.system(size: 13, weight: .semibold).monospacedDigit())
                    }
                    Spacer()
                }
                Text(L("Ada kaliteyi ve gerekirse piksel boyutunu o sınırın altına inecek şekilde ayarlar.", "Ada lowers the quality and, if needed, the pixel size to get under that limit.")).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Text(L("Sonuç JPEG olur (PNG/HEIC dahil); şeffaf alanlar beyaz olur, konum bilgisi silinir.", "The result is a JPEG (including PNG/HEIC); transparent areas become white and location data is removed."))
                .font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            SaveRow(store: store)
            RunButton(title: L("Küçült", "Shrink")) { store.runImageCompress() }
        }
    }
}

struct ImgResizePage: View {
    @ObservedObject var store: MagicStore
    var body: some View {
        VStack(spacing: 10) {
            Text(L("Şimdi: \(store.origW) × \(store.origH) piksel", "Now: \(store.origW) × \(store.origH) px")).font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                field(L("Genişlik", "Width"), $store.wText).onChange(of: store.wText) { store.widthEdited($0) }
                Image(systemName: store.keepRatio ? "link" : "link.badge.plus").font(.system(size: 12)).foregroundStyle(.secondary)
                field(L("Yükseklik", "Height"), $store.hText).onChange(of: store.hText) { store.heightEdited($0) }
            }
            Toggle(L("Oranı koru", "Keep ratio"), isOn: $store.keepRatio).font(.system(size: 12)).toggleStyle(.switch).controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(L("JPEG/HEIC → JPEG, PNG/TIFF/GIF → PNG olarak kaydedilir.", "JPEG/HEIC → JPEG, PNG/TIFF/GIF → PNG.")).font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            SaveRow(store: store)
            RunButton(title: L("Uygula", "Apply"), enabled: Int(store.wText) != nil && Int(store.hText) != nil) { store.runImageResize() }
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
                MagicBig(icon: "doc.text", title: L("Hafif sıkıştır", "Light compression"), sub: L("Metin aynı kalır; görseller küçülür", "Text stays the same; images get smaller")) { store.runDocCompress() }
                MagicBig(icon: "photo.stack", title: L("Güçlü sıkıştır", "Strong compression"), sub: L("Sayfalar görsele döner; metin seçilemez", "Pages become images; text is not selectable")) { store.runDocCompress(strong: true) }
                Text(L("Hafif sıkıştırma bazı PDF'lerde (zaten sıkışık ya da yalnız metin) küçülme sağlamaz; Ada bunu açıkça söyler ve bir şey kaydetmez.", "Light compression may not shrink some PDFs (already compact or text-only); Ada says so clearly and saves nothing."))
                    .font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                MagicBig(icon: "arrow.down.right.and.arrow.up.left", title: L("Sıkıştır", "Compress"), sub: L("İçindeki büyük görseller küçülür", "Large images inside get smaller")) { store.runDocCompress() }
                Text(L("Belgenin metni, biçimi ve yapısı aynı kalır; yalnız içine gömülü büyük görseller yeniden sıkıştırılır. Görsel yoksa dosya küçülmez ve bir şey kaydedilmez.", "The document's text, formatting and structure stay the same; only large embedded images are recompressed. If there are none, the file does not shrink and nothing is saved."))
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
                Text(L("\(store.picked.count)/\(n) sayfa seçili", "\(store.picked.count)/\(n) pages selected")).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button(L("Hepsi", "All")) { store.picked = Set(0..<n) }.buttonStyle(.plain).font(.system(size: 11))
                Button(L("Hiçbiri", "None")) { store.picked = [] }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                    ForEach(0..<shown, id: \.self) { i in
                        PageCell(store: store, index: i)
                    }
                }.padding(.vertical, 2)
            }.scrollIndicators(.never)
            SaveRow(store: store)
            RunButton(title: store.picked.isEmpty ? L("Dosya oluştur", "Create file") : L("Dosya oluştur (\(store.picked.count) sayfa)", "Create file (\(store.picked.count) pages)"), enabled: !store.picked.isEmpty) { store.exportSelection() }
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
                HStack { Text(L("Kalite", "Quality")).font(.system(size: 12)); Spacer(); Text("%\(Int(store.fmtQuality * 100))").font(.system(size: 12).monospacedDigit()) }
                Slider(value: $store.fmtQuality, in: 0.1...1)
            }
            Text(L("WebP'e dönüştürme yok: macOS WebP dosyası okuyabiliyor ama yazamıyor. WebP dosyalarını diğer biçimlere çevirebilirsin.", "No conversion to WebP: macOS can read WebP but cannot write it. You can convert WebP files to other formats."))
                .font(.system(size: 9)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            SaveRow(store: store)
            RunButton(title: L("Dönüştür", "Convert")) { store.runImageConvert() }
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
                Text(L("Kütüphane klasörü henüz seçilmedi.\nİlk dosyayı oluştururken sorulur; şimdi de seçebilirsin.", "No library folder chosen yet.\nYou are asked when you create the first file; you can also choose one now."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                MagicSmall(title: L("Klasör seç…", "Choose folder…")) { store.pickLibrary() }
                Spacer()
            } else if items.isEmpty {
                Spacer()
                Text(L("Kütüphane boş. Oluşturduğun dosyalar burada listelenir.", "The library is empty. Files you create are listed here.")).font(.system(size: 12)).foregroundStyle(.secondary)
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
            if hover { Button { NSWorkspace.shared.activateFileViewerSelecting([u]) } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.plain).help(L("Finder'da göster", "Show in Finder")) }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.white.opacity(hover ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle()).onHover { hover = $0 }
        .onTapGesture { NSWorkspace.shared.open(u) }
        .onDrag { NSItemProvider(object: u as NSURL) }
    }
}
