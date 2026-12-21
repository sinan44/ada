import AppKit
import PDFKit
import ImageIO
import UniformTypeIdentifiers

// MARK: - Görev 13: Sihirli araç (görsel küçült/yeniden boyutlandır, belge sıkıştır/sayfa seç)
// Her şey yerel: ImageIO, PDFKit, zip/unzip, Pages/Numbers/Keynote (kuruluysa). Orijinal dosya asla değişmez.

struct MagicError: Error { let msg: String; init(_ m: String) { msg = m } }

enum MagicKind {
    case image, pdf, word, sheet, slides, pages, numbers, keynote, other

    static func of(_ u: URL) -> MagicKind {
        switch u.pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "bmp", "gif", "webp": return .image
        case "pdf": return .pdf
        case "docx", "doc", "rtf", "odt", "txt": return .word
        case "xlsx", "xls": return .sheet
        case "pptx", "ppt": return .slides
        case "pages": return .pages
        case "numbers": return .numbers
        case "key": return .keynote
        default: return .other
        }
    }
    var label: String {
        switch self {
        case .image: L("Görsel", "Image"); case .pdf: "PDF"; case .word: "Word belgesi"; case .sheet: "Excel tablosu"
        case .slides: "PowerPoint sunumu"; case .pages: "Pages belgesi"; case .numbers: "Numbers tablosu"
        case .keynote: "Keynote sunumu"; case .other: "Desteklenmeyen dosya"
        }
    }
    var isDocument: Bool { self != .image && self != .other }
}

enum MagicEngine {
    // MARK: Yetenekler

    /// OOXML (zip) biçimleri: içindeki görseller güvenle yeniden sıkıştırılabilir.
    static func isOOXML(_ u: URL) -> Bool { ["docx", "xlsx", "pptx"].contains(u.pathExtension.lowercased()) }

    /// nil = yapılabilir; aksi halde kullanıcıya gösterilecek neden.
    static func compressBlock(_ u: URL, _ k: MagicKind) -> String? {
        switch k {
        case .image, .pdf: return nil
        case .other: return L("Bu dosya türü desteklenmiyor.", "This file type is not supported.")
        default:
            if isOOXML(u) { return nil }
            if [.pages, .numbers, .keynote].contains(k) { return L("Pages/Numbers/Keynote dosyaları içlerindeki sağlama bilgisi yüzünden dışarıdan küçültülürse bozulabilir; bu yüzden Ada dokunmaz. Önce PDF'e aktarıp PDF'i sıkıştırabilirsin (\"Seç\" → Dosya oluştur).", "Pages/Numbers/Keynote files can break if shrunk from outside because of their internal integrity data, so Ada leaves them alone. You can export to PDF first and compress the PDF (\"Select\" → Create file).")
            }
            let ne = k == .word ? "docx" : k == .sheet ? "xlsx" : "pptx"
            return L("Eski \(u.pathExtension.uppercased()) biçimi güvenle küçültülemez. Dosyayı .\(ne) olarak kaydedip tekrar dene.", "The old \(u.pathExtension.uppercased()) format can't be shrunk safely. Save the file as .\(ne) and try again.")
        }
    }

    static func converterApp(_ k: MagicKind) -> (name: String, bundle: String)? {
        switch k {
        case .word, .pages: return ("Pages", "com.apple.iWork.Pages")
        case .sheet, .numbers: return ("Numbers", "com.apple.iWork.Numbers")
        case .slides, .keynote: return ("Keynote", "com.apple.iWork.Keynote")
        default: return nil
        }
    }
    static func installed(_ bundle: String) -> Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) != nil }

    static func selectBlock(_ k: MagicKind) -> String? {
        switch k {
        case .pdf: return nil
        case .image, .other: return L("Bu dosya türünde sayfa seçilemez.", "Pages can't be selected for this file type.")
        default:
            if let c = converterApp(k), installed(c.bundle) { return nil }
            if k == .word { return nil }   // Pages yoksa yerel metin dönüştürücü
            let n = converterApp(k)?.name ?? "Pages/Numbers/Keynote"
            return L("Bu biçimi PDF'e çevirmek için macOS'ta \(n) kurulu olmalı (App Store'dan ücretsiz). Kurulu değil, bu yüzden sayfa seçilemiyor.", "To convert this format to PDF, \(n) must be installed on macOS (free from the App Store). It isn't installed, so pages can't be selected.")
        }
    }

    // MARK: Yardımcılar

    static func size(_ u: URL) -> Int {
        ((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize) ?? 0
    }
    static func fmt(_ n: Int) -> String {
        let f = ByteCountFormatter(); f.countStyle = .file
        return f.string(fromByteCount: Int64(n))
    }

    static var tempRoot: URL {
        let u = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Caches/Ada/magic")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static func newTemp(_ ext: String = "") -> URL {
        tempRoot.appendingPathComponent(UUID().uuidString + (ext.isEmpty ? "" : "." + ext))
    }
    static func cleanTemp() { try? FileManager.default.removeItem(at: tempRoot) }

    /// Aynı adda dosya varsa " 2", " 3"… ekler; orijinalin üstüne asla yazmaz.
    static func uniqueURL(dir: URL, base: String, suffix: String, ext: String) -> URL {
        let fm = FileManager.default
        var u = dir.appendingPathComponent(base + suffix + "." + ext)
        var i = 2
        while fm.fileExists(atPath: u.path) { u = dir.appendingPathComponent("\(base)\(suffix) \(i)." + ext); i += 1 }
        return u
    }

    // MARK: Görsel

    static func pixelSize(_ u: URL) -> (Int, Int)? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let o = (p[kCGImagePropertyOrientation] as? Int) ?? 1
        return o >= 5 ? (h, w) : (w, h)
    }

    /// Yönü düzeltilmiş görsel; en uzun kenar `maxPixel` ile sınırlanır.
    static func loadImage(_ u: URL, maxPixel: Int) throws -> CGImage {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { throw MagicError(L("Görsel okunamadı.", "Could not read the image.")) }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceThumbnailMaxPixelSize: maxPixel]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary) else { throw MagicError(L("Görsel çözülemedi.", "Could not decode the image.")) }
        return cg
    }

    static func hasAlpha(_ cg: CGImage) -> Bool {
        switch cg.alphaInfo { case .none, .noneSkipFirst, .noneSkipLast: return false; default: return true }
    }

    /// Şeffaflığı beyaza yatırır (JPEG alfa taşımaz).
    static func flattened(_ cg: CGImage) -> CGImage {
        guard hasAlpha(cg), let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return cg }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return ctx.makeImage() ?? cg
    }

    static func encode(_ cg: CGImage, type: UTType, quality: Double) -> Data? {
        let img = type == .jpeg ? flattened(cg) : cg
        let d = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(d, type.identifier as CFString, 1, nil) else { return nil }
        var opts: [CFString: Any] = [:]
        if MagicFormat.lossy.contains(type.identifier) { opts[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(dest, img, opts as CFDictionary)
        return CGImageDestinationFinalize(dest) ? d as Data : nil
    }

    static func resized(_ cg: CGImage, w: Int, h: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// Görseli JPEG olarak küçültür. targetBytes verilirse kaliteyi (gerekirse boyutu) ona göre ayarlar.
    static func compressImage(_ u: URL, quality: Double, targetBytes: Int?) throws -> Data {
        guard let (pw, ph) = pixelSize(u) else { throw MagicError(L("Görsel okunamadı.", "Could not read the image.")) }
        var cg = try loadImage(u, maxPixel: max(pw, ph))
        guard let tb = targetBytes else {
            guard let d = encode(cg, type: .jpeg, quality: quality) else { throw MagicError(L("Görsel yazılamadı.", "Could not write the image.")) }
            return d
        }
        for _ in 0..<4 {
            var lo = 0.05, hi = 0.92, best: Data?
            if let d = encode(cg, type: .jpeg, quality: lo), d.count > tb {
                // en düşük kalitede bile büyük: boyutu küçült
                let k = max(0.4, min(0.9, (Double(tb) / Double(d.count)).squareRoot() * 0.95))
                let nw = max(16, Int(Double(cg.width) * k)), nh = max(16, Int(Double(cg.height) * k))
                guard let r = resized(cg, w: nw, h: nh) else { throw MagicError(L("Görsel küçültülemedi.", "Could not shrink the image.")) }
                cg = r; continue
            } else { best = encode(cg, type: .jpeg, quality: lo) }
            for _ in 0..<7 {
                let mid = (lo + hi) / 2
                if let d = encode(cg, type: .jpeg, quality: mid), d.count <= tb { best = d; lo = mid } else { hi = mid }
            }
            if let b = best { return b }
        }
        throw MagicError(L("Hedef boyuta ulaşılamadı; daha büyük bir hedef dene.", "Could not reach the target size; try a larger target."))
    }

    /// Pikselleri değiştirir; JPEG/HEIC/diğer → JPEG, PNG/TIFF/GIF → PNG.
    static func resizeImage(_ u: URL, w: Int, h: Int) throws -> (Data, String) {
        guard w >= 1, h >= 1, w <= 20000, h <= 20000 else { throw MagicError(L("Genişlik/yükseklik 1–20000 arasında olmalı.", "Width/height must be between 1 and 20000.")) }
        let (pw, ph) = pixelSize(u) ?? (0, 0)
        let base = try loadImage(u, maxPixel: min(max(pw, ph), max(w, h)))   // küçültürken önce ImageIO ile ucuzca indir
        guard let out = resized(base, w: w, h: h) else { throw MagicError(L("Görsel yeniden boyutlandırılamadı.", "Could not resize the image.")) }
        let ext = u.pathExtension.lowercased()
        let png = ["png", "tif", "tiff", "gif", "bmp"].contains(ext)
        guard let d = encode(out, type: png ? .png : .jpeg, quality: 0.9) else { throw MagicError(L("Görsel yazılamadı.", "Could not write the image.")) }
        return (d, png ? "png" : "jpg")
    }

    // MARK: PDF

    /// Hafif: metin/vektör aynı kalır, görseller JPEG + ekran çözünürlüğü.
    static func pdfLight(_ doc: PDFDocument, out: URL) throws {
        let ok = doc.write(to: out, withOptions: [PDFDocumentWriteOption.saveImagesAsJPEGOption: true,
                                                  PDFDocumentWriteOption.optimizeImagesForScreenOption: true])
        if !ok { throw MagicError(L("PDF yazılamadı.", "Could not write the PDF.")) }
    }

    /// Güçlü: her sayfa düşük çözünürlüklü JPEG'e çevrilir (metin seçilemez olur).
    static func pdfStrong(_ doc: PDFDocument, out: URL, progress: @escaping (Int, Int) -> Void) throws {
        let n = doc.pageCount
        guard n > 0 else { throw MagicError(L("PDF boş.", "The PDF is empty.")) }
        guard let ctx = CGContext(out as CFURL, mediaBox: nil, nil) else { throw MagicError(L("PDF yazılamadı.", "Could not write the PDF.")) }
        let dpi: CGFloat = 110
        for i in 0..<n {
            if Task.isCancelled { ctx.closePDF(); try? FileManager.default.removeItem(at: out); throw MagicError(L("İptal edildi.", "Cancelled.")) }
            try autoreleasepool {
                guard let page = doc.page(at: i) else { return }
                let b = page.bounds(for: .mediaBox)
                let rot = page.rotation % 180 != 0
                let pw = rot ? b.height : b.width, ph = rot ? b.width : b.height
                let img = page.thumbnail(of: NSSize(width: pw * dpi / 72, height: ph * dpi / 72), for: .mediaBox)
                guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
                      let jpg = encode(cg, type: .jpeg, quality: 0.55),
                      let prov = CGDataProvider(data: jpg as CFData),
                      let cj = CGImage(jpegDataProviderSource: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
                else { throw MagicError(L("Sayfa \(i + 1) işlenemedi.", "Page \(i + 1) could not be processed.")) }
                var box = CGRect(x: 0, y: 0, width: pw, height: ph)
                ctx.beginPage(mediaBox: &box)
                ctx.draw(cj, in: box)
                ctx.endPage()
            }
            progress(i + 1, n)
        }
        ctx.closePDF()
    }

    static func pdfExtract(_ doc: PDFDocument, pages: [Int], out: URL) throws {
        let nd = PDFDocument()
        for (k, i) in pages.enumerated() {
            guard let p = doc.page(at: i)?.copy() as? PDFPage else { throw MagicError(L("Sayfa \(i + 1) okunamadı.", "Page \(i + 1) could not be read.")) }
            nd.insert(p, at: k)
        }
        guard nd.write(to: out) else { throw MagicError(L("PDF yazılamadı.", "Could not write the PDF.")) }
    }

    // MARK: OOXML (docx/xlsx/pptx)

    @discardableResult
    static func run(_ exe: String, _ args: [String], cwd: URL? = nil) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = args; p.currentDirectoryURL = cwd
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        return p.terminationStatus
    }

    /// İçindeki büyük JPEG/PNG görselleri küçültür; dosya yapısı ve adları aynı kalır. Küçülme yoksa hata verir.
    static func compressOOXML(_ u: URL, out: URL) throws {
        let fm = FileManager.default
        let work = newTemp(); try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let x = work.appendingPathComponent("x")
        guard try run("/usr/bin/unzip", ["-q", "-o", u.path, "-d", x.path]) == 0 else { throw MagicError(L("Dosya açılamadı (bozuk olabilir).", "Could not open the file (it may be corrupted).")) }
        var changed = 0
        if let en = fm.enumerator(at: x, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) {
            for case let f as URL in en {
                let ext = f.pathExtension.lowercased()
                guard ["jpg", "jpeg", "png"].contains(ext), size(f) > 60_000 else { continue }
                try autoreleasepool {
                    guard let (w, h) = pixelSize(f) else { return }
                    let cap = 1600
                    guard let cg = try? loadImage(f, maxPixel: min(max(w, h), cap)) else { return }
                    let data = encode(cg, type: ext == "png" ? .png : .jpeg, quality: 0.6)
                    if let d = data, d.count < size(f) * 95 / 100 { try d.write(to: f); changed += 1 }
                }
            }
        }
        if changed == 0 { throw MagicError(L("Bu dosyada küçültülebilir büyük görsel yok; metin ve yapı zaten sıkışık. Dosya değişmedi.", "This file has no large images to shrink; text and structure are already compact. The file was not changed.")) }
        let tmp = work.appendingPathComponent("o.zip")
        _ = try run("/usr/bin/zip", ["-X", "-9", "-q", tmp.path, "[Content_Types].xml"], cwd: x)
        guard try run("/usr/bin/zip", ["-X", "-9", "-r", "-q", tmp.path, ".", "-x", "[Content_Types].xml"], cwd: x) == 0 else { throw MagicError("Dosya yeniden paketlenemedi.") }
        guard try run("/usr/bin/unzip", ["-tq", tmp.path]) == 0 else { throw MagicError(L("Sonuç doğrulanamadı; dosya yazılmadı.", "The result could not be verified; nothing was written.")) }
        if size(tmp) >= size(u) * 98 / 100 { throw MagicError(L("Anlamlı bir küçülme olmadı; dosya değişmedi.", "There was no meaningful size reduction; the file was not changed.")) }
        try fm.copyItem(at: tmp, to: out)
    }

    // MARK: Belge → PDF (Seç için)

    static func esc(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }

    /// Pages/Numbers/Keynote'u AppleScript ile sürüp PDF'e aktarır (orijinalin geçici kopyası açılır).
    static func exportWithIWork(_ u: URL, app: String, out: URL) throws {
        let fm = FileManager.default
        let copy = newTemp(u.pathExtension)
        try fm.copyItem(at: u, to: copy)
        defer { try? fm.removeItem(at: copy) }
        let wasRunning = NSWorkspace.shared.runningApplications.contains { $0.localizedName == app }
        let src = """
        with timeout of 240 seconds
          tell application "\(app)"
            set d to open (POSIX file "\(esc(copy.path))")
            export d to (POSIX file "\(esc(out.path))") as PDF
            close d saving no
            \(wasRunning ? "" : "quit")
          end tell
        end timeout
        """
        var err: NSDictionary?
        _ = NSAppleScript(source: src)?.executeAndReturnError(&err)
        if let e = err {
            let code = (e[NSAppleScript.errorNumber] as? Int) ?? 0
            Log.w("iWork export hata: \(e)")
            if code == -1743 { throw MagicError(L("Ada'nın \(app)'i denetlemesine izin verilmemiş. Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon bölümünden Ada için \(app)'i aç.", "Ada is not allowed to control \(app). Open System Settings › Privacy & Security › Automation and enable \(app) for Ada.")) }
            throw MagicError(L("\(app) belgeyi PDF'e çeviremedi (\((e[NSAppleScript.errorMessage] as? String) ?? "kod \(code)")).", "\(app) could not convert the document to PDF (\((e[NSAppleScript.errorMessage] as? String) ?? "code \(code)"))."))
        }
        guard fm.fileExists(atPath: out.path), size(out) > 0 else { throw MagicError(L("\(app) PDF üretmedi.", "\(app) did not produce a PDF.")) }
    }

    /// Pages yoksa Word/RTF/metin için yerel dönüştürücü (yaklaşık görünüm). Ana iş parçacığında çalışmalı.
    @MainActor static func nativeWordToPDF(_ u: URL, out: URL) throws {
        let attr: NSAttributedString
        do { attr = try NSAttributedString(url: u, options: [:], documentAttributes: nil) }
        catch { throw MagicError(L("Belge okunamadı: \(error.localizedDescription)", "Could not read the document: \(error.localizedDescription)")) }
        let pi = NSPrintInfo()
        pi.paperSize = NSSize(width: 595, height: 842)
        pi.topMargin = 56; pi.bottomMargin = 56; pi.leftMargin = 56; pi.rightMargin = 56
        pi.jobDisposition = .save
        pi.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = out
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 595 - 112, height: 100))
        tv.textStorage?.setAttributedString(attr)
        tv.isVerticallyResizable = true; tv.textContainer?.widthTracksTextView = true
        if let lm = tv.layoutManager, let tc = tv.textContainer {
            lm.ensureLayout(for: tc)
            tv.frame.size.height = max(100, lm.usedRect(for: tc).height + 20)
        }
        let op = NSPrintOperation(view: tv, printInfo: pi)
        op.showsPrintPanel = false; op.showsProgressPanel = false
        guard op.run(), FileManager.default.fileExists(atPath: out.path) else { throw MagicError(L("Belge PDF'e çevrilemedi.", "Could not convert the document to PDF.")) }
    }
}

/// Dönüştürme biçimleri (ImageIO'nun yazabildikleri). WebP: macOS yazamaz.
struct MagicFormat: Identifiable, Hashable {
    let id: String, name: String, ext: String, lossy: Bool, note: String
    static let lossy: Set<String> = ["public.jpeg", "public.heic", "public.avif", "public.jpeg-2000"]
    static let all: [MagicFormat] = [
        .init(id: "public.png", name: "PNG", ext: "png", lossy: false, note: L("Kayıpsız, şeffaflığı korur", "Lossless, keeps transparency")),
        .init(id: "public.jpeg", name: "JPEG", ext: "jpg", lossy: true, note: L("Her yerde açılır; şeffaflık beyaz olur", "Opens everywhere; transparency becomes white")),
        .init(id: "public.heic", name: "HEIC", ext: "heic", lossy: true, note: L("JPEG'den ~%40 küçük; Apple cihazlarda açılır", "~40% smaller than JPEG; opens on Apple devices")),
        .init(id: "public.avif", name: "AVIF", ext: "avif", lossy: true, note: L("Çok küçük dosya; yeni tarayıcılarda açılır", "Very small file; opens in modern browsers")),
        .init(id: "public.tiff", name: "TIFF", ext: "tiff", lossy: false, note: L("Kayıpsız, büyük; baskı/arşiv için", "Lossless, large; for print/archive")),
        .init(id: "com.compuserve.gif", name: "GIF", ext: "gif", lossy: false, note: L("256 renk; basit grafikler için", "256 colors; for simple graphics")),
        .init(id: "com.microsoft.bmp", name: "BMP", ext: "bmp", lossy: false, note: L("Sıkıştırmasız, çok büyük", "Uncompressed, very large")),
    ]
    static func writable(_ id: String) -> Bool {
        (CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []).contains(id)
    }
}

// MARK: - Yardımcı işlem (ağır işler ayrı işlemde; PDFKit/ImageIO belleği iş bitince tamamen geri döner)

/// `Ada --magic <işlem> …`: ana uygulama yerine çalışan, işi yapıp çıkan işlem.
/// Çıktı satırları: `P metin` (ilerleme), `PAGES n`, `OK`, `ERR mesaj`.
enum MagicWorker {
    static func main(_ a: [String]) -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        func u(_ i: Int) -> URL { URL(fileURLWithPath: a[i]) }
        do {
            switch a[0] {
            case "imgc":    // in out quality targetBytes(0=yok)
                let tb = Int(a[4]) ?? 0
                let d = try MagicEngine.compressImage(u(1), quality: Double(a[3]) ?? 0.6, targetBytes: tb > 0 ? tb : nil)
                try d.write(to: u(2))
            case "imgr":    // in out w h
                let (d, _) = try MagicEngine.resizeImage(u(1), w: Int(a[3]) ?? 0, h: Int(a[4]) ?? 0)
                try d.write(to: u(2))
            case "pdfl", "pdfs":
                guard let doc = PDFDocument(url: u(1)) else { throw MagicError(L("PDF açılamadı (bozuk ya da şifreli olabilir).", "Could not open the PDF (it may be corrupted or encrypted).")) }
                if doc.isLocked { throw MagicError(L("PDF şifreli; Ada şifreli dosyaları işlemez.", "The PDF is encrypted; Ada does not process encrypted files.")) }
                if a[0] == "pdfl" { try MagicEngine.pdfLight(doc, out: u(2)) }
                else { try MagicEngine.pdfStrong(doc, out: u(2)) { i, n in print("P Sayfa \(i)/\(n)") } }
            case "imgf":    // in out uti quality
                guard let t = UTType(a[3]), MagicFormat.writable(a[3]) else { throw MagicError(L("Bu biçim bu macOS'ta yazılamıyor.", "This format can't be written on this macOS.")) }
                let (pw, ph) = MagicEngine.pixelSize(u(1)) ?? (0, 0)
                let cg = try MagicEngine.loadImage(u(1), maxPixel: max(pw, ph))
                guard let d = MagicEngine.encode(cg, type: t, quality: Double(a[4]) ?? 0.85) else { throw MagicError(L("Görsel bu biçimde yazılamadı.", "Could not write the image in this format.")) }
                try d.write(to: u(2))
            case "ooxml": try MagicEngine.compressOOXML(u(1), out: u(2))
            case "thumbs":  // in outDir
                guard let doc = PDFDocument(url: u(1)) else { throw MagicError(L("PDF açılamadı (bozuk olabilir).", "Could not open the PDF (it may be corrupted).")) }
                if doc.isLocked { throw MagicError(L("PDF şifreli; Ada şifreli dosyaları işlemez.", "The PDF is encrypted; Ada does not process encrypted files.")) }
                let n = min(doc.pageCount, 400)
                for i in 0..<n {
                    autoreleasepool {
                        guard let p = doc.page(at: i) else { return }
                        let img = p.thumbnail(of: NSSize(width: 144, height: 192), for: .mediaBox)
                        if let t = img.tiffRepresentation, let r = NSBitmapImageRep(data: t), let png = r.representation(using: .png, properties: [:]) {
                            try? png.write(to: u(2).appendingPathComponent("\(i).png"))
                        }
                    }
                }
                print("PAGES \(doc.pageCount) \(n)")
            case "extract": // in out 0,2,5
                guard let doc = PDFDocument(url: u(1)) else { throw MagicError(L("PDF açılamadı.", "Could not open the PDF.")) }
                try MagicEngine.pdfExtract(doc, pages: a[3].split(separator: ",").compactMap { Int($0) }, out: u(2))
            case "conv":    // in out Pages|Numbers|Keynote|native
                if a[3] == "native" {
                    _ = NSApplication.shared
                    try MainActor.assumeIsolated { try MagicEngine.nativeWordToPDF(u(1), out: u(2)) }
                } else { try MagicEngine.exportWithIWork(u(1), app: a[3], out: u(2)) }
            default: throw MagicError(L("Bilinmeyen işlem.", "Unknown operation."))
            }
            print("OK"); exit(0)
        } catch let e as MagicError { print("ERR \(e.msg)"); exit(1) }
        catch { print("ERR \(error.localizedDescription)"); exit(1) }
    }

    /// Alt işlemi çalıştırır; dönüş: "OK" öncesi tüm satırlar. Görev iptal edilirse işlem öldürülür.
    static func run(_ args: [String], progress: (@Sendable (String) -> Void)? = nil) async throws -> [String] {
        guard let exe = Bundle.main.executablePath else { throw MagicError(L("Ada'nın çalıştırılabilir dosyası bulunamadı.", "Could not find Ada's executable.")) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = ["--magic"] + args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        let box = LineBox(progress)
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            box.feed(d)
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<[String], Error>) in
                p.terminationHandler = { pr in
                    pipe.fileHandleForReading.readabilityHandler = nil
                    box.feed(pipe.fileHandleForReading.availableData)
                    let lines = box.lines
                    if let e = lines.last(where: { $0.hasPrefix("ERR ") }) { c.resume(throwing: MagicError(String(e.dropFirst(4)))) }
                    else if pr.terminationStatus == 0 && lines.contains("OK") { c.resume(returning: lines) }
                    else if pr.terminationReason == .uncaughtSignal { c.resume(throwing: MagicError(L("İşlem durduruldu.", "The operation was stopped."))) }
                    else { c.resume(throwing: MagicError(L("İşlem beklenmedik şekilde bitti (kod \(pr.terminationStatus)).", "The operation ended unexpectedly (code \(pr.terminationStatus))."))) }
                }
                do { try p.run() } catch { c.resume(throwing: MagicError(L("Yardımcı işlem başlatılamadı: \(error.localizedDescription)", "Could not start the helper process: \(error.localizedDescription)"))) }
            }
        } onCancel: { if p.isRunning { p.terminate() } }
    }
}

final class LineBox: @unchecked Sendable {
    private let lock = NSLock()
    private var buf = Data(), all: [String] = []
    private let progress: (@Sendable (String) -> Void)?
    init(_ p: (@Sendable (String) -> Void)?) { progress = p }
    var lines: [String] { lock.lock(); defer { lock.unlock() }; return all }
    func feed(_ d: Data) {
        lock.lock(); buf.append(d)
        var out: [String] = []
        while let nl = buf.firstIndex(of: 10) {
            out.append(String(decoding: buf[buf.startIndex..<nl], as: UTF8.self)); buf.removeSubrange(buf.startIndex...nl)
        }
        all.append(contentsOf: out); lock.unlock()
        for l in out where l.hasPrefix("P ") { progress?(String(l.dropFirst(2))) }
    }
}

// MARK: - Depo (durum + akış)

@MainActor
final class MagicStore: ObservableObject {
    enum Page { case pick, library, imgConvert, fromClip, fromShelf, options, imgCompress, imgResize, docCompress, docSelect, working, result }

    @Published var page: Page = .pick
    @Published var file: URL?
    @Published var kind: MagicKind = .other
    @Published var progress = ""
    @Published var resultOK = true
    @Published var resultText = ""
    @Published var resultURL: URL?
    @Published var outDir: URL?                 // yalnız test için geçersiz kılma
    @Published var libraryDir: URL? = MagicStore.loadLibrary()
    @Published var fmtID = "public.png"
    @Published var fmtQuality = 0.85
    private var pendingAfterPick: (() -> Void)?

    // Görsel ayarları
    @Published var imgMode = 0                  // 0 kalite, 1 hedef boyut
    @Published var quality = 0.6
    @Published var targetMB = 1.0
    @Published var wText = ""
    @Published var hText = ""
    @Published var keepRatio = true
    var origW = 0, origH = 0

    // Sayfa seçimi (PDF işlemleri ayrı işlemde; burada yalnız küçük resimler okunur)
    @Published var pageCount = 0
    @Published var shownPages = 0
    @Published var picked: Set<Int> = []
    private var selPDF: URL?
    private var thumbDir: URL?
    let thumbs: NSCache<NSNumber, NSImage> = { let c = NSCache<NSNumber, NSImage>(); c.countLimit = 48; return c }()

    var clip: ClipStore?
    var shelf: ShelfStore?
    var onToast: ((String) -> Void)?
    var onNotify: (() -> Void)?
    private var task: Task<Void, Never>?

    var saveDirName: String { (outDir ?? libraryDir)?.lastPathComponent ?? L("seçilmedi", "not chosen") }
    private var saveDir: URL { outDir ?? libraryDir ?? URL(fileURLWithPath: NSHomeDirectory() + "/Downloads/Ada") }

    // MARK: Kütüphane klasörü (tek çıktı klasörü; kalıcı yer imi)
    static func loadLibrary() -> URL? {
        guard let d = UserDefaults.standard.data(forKey: "magic.library") else { return nil }
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: d, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        _ = u.startAccessingSecurityScopedResource()
        return u
    }
    func resetLibrary() {
        libraryDir?.stopAccessingSecurityScopedResource()
        UserDefaults.standard.removeObject(forKey: "magic.library"); libraryDir = nil
    }
    /// İlk çıktıda (ya da Değiştir'de) klasör seçtirir; seçim kalıcıdır. Ada yalnız buraya yazar.
    func pickLibrary(then: (() -> Void)? = nil) {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true; p.allowsMultipleSelection = false
        let def = URL(fileURLWithPath: NSHomeDirectory() + "/Downloads/Ada")
        try? FileManager.default.createDirectory(at: def, withIntermediateDirectories: true)
        p.directoryURL = libraryDir ?? def
        p.prompt = L("Bu klasörü kullan", "Use this folder"); p.message = L("Sihirli araç sonuçları hep bu klasöre yazılır (Kütüphane). Önerilen: İndirilenler/Ada", "Magic tool results are always written to this folder (Library). Suggested: Downloads/Ada")
        p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        NSApp.activate(ignoringOtherApps: true)
        p.begin { [weak self] r in
            guard r == .OK, let u = p.url else { return }
            MainActor.assumeIsolated {
                guard let s = self else { return }
                if let b = try? u.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                    UserDefaults.standard.set(b, forKey: "magic.library")
                }
                _ = u.startAccessingSecurityScopedResource()
                s.libraryDir = u; s.onToast?(L("Kütüphane: \(u.lastPathComponent)", "Library: \(u.lastPathComponent)"))
                then?()
            }
        }
    }
    /// Klasör yoksa önce seçtirir, sonra işi başlatır.
    private func needLibrary(_ go: @escaping () -> Void) -> Bool {
        if outDir != nil || libraryDir != nil { return true }
        pickLibrary(then: go); return false
    }

    struct LibItem: Identifiable { let id: URL; let size: Int; let date: Date }
    func libraryItems() -> [LibItem] {
        guard let d = libraryDir,
              let fs = try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else { return [] }
        return fs.compactMap { u in
            let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey])
            return LibItem(id: u, size: v?.fileSize ?? 0, date: v?.contentModificationDate ?? .distantPast)
        }.sorted { $0.date > $1.date }.prefix(100).map { $0 }
    }

    // MARK: Dosya seçimi

    func choose(_ url: URL) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { onToast?(L("Dosya bulunamadı", "File not found")); return }
        guard !isDir.boolValue else { onToast?(L("Klasör değil, bir dosya seç", "Not a folder, pick a file")); return }
        release()
        file = url; kind = MagicKind.of(url)
        if kind == .image, let (w, h) = MagicEngine.pixelSize(url) {
            origW = w; origH = h; wText = "\(w)"; hText = "\(h)"
        }
        page = .options
        Log.w("sihirli: seçildi \(url.lastPathComponent) tür=\(kind.label) boyut=\(MagicEngine.size(url))")
    }

    func drop(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier("public.file-url") }) else { return false }
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if let url { self.choose(url) } else { self.onToast?(L("Bırakılan öğe okunamadı", "Could not read the dropped item")) }
            } }
        }
        return true
    }

    func pickFromMac() {
        let p = NSOpenPanel()
        p.canChooseFiles = true; p.canChooseDirectories = false; p.allowsMultipleSelection = false
        p.prompt = L("Seç", "Choose"); p.message = L("Küçültülecek ya da düzenlenecek dosyayı seç (orijinali değişmez)", "Choose the file to shrink or edit (the original is never changed)")
        p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        NSApp.activate(ignoringOtherApps: true)
        p.begin { [weak self] r in if r == .OK, let u = p.url { MainActor.assumeIsolated { self?.choose(u) } } }
    }

    func pickSaveDir() {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true; p.allowsMultipleSelection = false
        p.prompt = "Buraya kaydet"; p.message = L("Sonuç dosyasının kaydedileceği klasör", "Folder where the result will be saved")
        p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        NSApp.activate(ignoringOtherApps: true)
        p.begin { [weak self] r in if r == .OK, let u = p.url { MainActor.assumeIsolated { self?.outDir = u } } }
    }

    /// Pano'dan seçilebilen dosyalar: görseller (Ada'nın kendi kopyası) ve Sihirli araç sonuçları.
    func clipCandidates() -> [ClipItem] {
        guard let c = clip else { return [] }
        var seen = Set<String>(), out: [ClipItem] = []
        for it in c.session + c.persistent {
            let path = it.kind == .file ? it.text : (it.kind == .image ? (it.imagePath ?? "") : "")
            guard !path.isEmpty, FileManager.default.fileExists(atPath: path), seen.insert(path).inserted else { continue }
            out.append(it); if out.count >= 40 { break }
        }
        return out
    }
    func clipPath(_ it: ClipItem) -> URL { URL(fileURLWithPath: it.kind == .file ? it.text : (it.imagePath ?? "")) }

    // MARK: Gezinti

    func back() {
        switch page {
        case .fromClip, .fromShelf, .library: page = .pick
        case .options: release(); file = nil; page = .pick
        case .imgCompress, .imgResize, .imgConvert, .docCompress: page = .options
        case .docSelect: closeSelection(); page = .options
        case .working: cancel()
        case .result: page = .options
        case .pick: break
        }
    }
    func newJob() { release(); file = nil; page = .pick }
    func cancel() { task?.cancel(); if page == .working { page = .options } }

    /// Bellek ve geçici dosyaları bırak.
    func release() {
        task?.cancel(); task = nil
        closeSelection()
        MagicEngine.cleanTemp()
    }
    func closeSelection() {
        pageCount = 0; shownPages = 0; picked = []; selPDF = nil
        if let d = thumbDir { try? FileManager.default.removeItem(at: d) }
        thumbDir = nil; thumbs.removeAllObjects()
    }

    func onPanelClose() {
        if page == .working { return }   // iş sürerken bırak
        if page == .docSelect { closeSelection(); page = .options }
        MagicEngine.cleanTemp()
    }

    // MARK: Ortak

    private func base(_ u: URL) -> String { u.deletingPathExtension().lastPathComponent }

    private func finish(old: Int, out: URL, verb: String, shrinks: Bool = true) {
        let n = MagicEngine.size(out)
        resultOK = true; resultURL = out
        resultText = shrinks ? "\(MagicEngine.fmt(old)) → \(MagicEngine.fmt(n))" : MagicEngine.fmt(n)
        clip?.addFile(out, source: "Sihirli araç")
        onToast?(shrinks ? "\(verb): \(MagicEngine.fmt(old)) → \(MagicEngine.fmt(n))" : "\(verb) · \(MagicEngine.fmt(n))")
        onNotify?()
        page = .result
        Log.w("sihirli: \(verb) \(out.lastPathComponent) \(old)→\(n)")
    }
    private func fail(_ msg: String) {
        resultOK = false; resultText = msg; resultURL = nil; page = .result
        onToast?(msg.count > 60 ? String(msg.prefix(57)) + "…" : msg)
        Log.w("sihirli hata: \(msg)")
    }

    /// İşi ayrı işlemde çalıştırır; ana uygulama donmaz ve bellek şişmez.
    private func work(_ text: String, out: URL, args: [String], verb: String, old: Int, shrinks: Bool = true, mustShrink: Bool = true) {
        progress = text; page = .working
        task = Task { @MainActor [weak self] in
            do {
                _ = try await MagicWorker.run(args) { t in
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.progress = t } }
                }
                guard let s = self, !Task.isCancelled else { try? FileManager.default.removeItem(at: out); return }
                if mustShrink, MagicEngine.size(out) >= old {
                    try? FileManager.default.removeItem(at: out)
                    s.fail(L("Sonuç orijinalden küçük çıkmadı; dosya zaten çok sıkışık. Hiçbir şey kaydedilmedi.", "The result was not smaller than the original; the file is already very compact. Nothing was saved."))
                } else { s.finish(old: old, out: out, verb: verb, shrinks: shrinks) }
            } catch let e as MagicError {
                try? FileManager.default.removeItem(at: out)
                if !Task.isCancelled { self?.fail(e.msg) }
            } catch { self?.fail(L("Beklenmeyen hata: \(error.localizedDescription)", "Unexpected error: \(error.localizedDescription)")) }
        }
    }

    private func ensureWritable() -> Bool {
        let d = saveDir
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: d.path, isDirectory: &isDir), isDir.boolValue, FileManager.default.isWritableFile(atPath: d.path) else {
            fail(L("Kayıt klasörüne (\(d.lastPathComponent)) yazılamıyor. Başka bir klasör seç.", "Can't write to the save folder (\(d.lastPathComponent)). Choose another folder.")); return false
        }
        return true
    }

    // MARK: Görsel

    func runImageConvert() {
        guard let f = file, let fm = MagicFormat.all.first(where: { $0.id == fmtID }) else { return }
        guard needLibrary({ [weak self] in self?.runImageConvert() }), ensureWritable() else { return }
        let out = MagicEngine.uniqueURL(dir: saveDir, base: base(f), suffix: "", ext: fm.ext)
        work(L("\(fm.name)'e dönüştürülüyor…", "Converting to \(fm.name)…"), out: out, args: ["imgf", f.path, out.path, fm.id, String(fmtQuality)],
             verb: "\(fm.name) oldu", old: MagicEngine.size(f), shrinks: true, mustShrink: false)
    }

    func runImageCompress() {
        guard needLibrary({ [weak self] in self?.runImageCompress() }) else { return }
        guard let f = file, ensureWritable() else { return }
        let out = MagicEngine.uniqueURL(dir: saveDir, base: base(f), suffix: "-kucuk", ext: "jpg")
        let tb = imgMode == 1 ? Int(targetMB * 1_000_000) : 0
        work(L("Görsel küçültülüyor…", "Shrinking image…"), out: out, args: ["imgc", f.path, out.path, String(quality), String(tb)], verb: L("Küçüldü", "Shrunk"), old: MagicEngine.size(f))
    }

    func runImageResize() {
        guard let f = file, let w = Int(wText), let h = Int(hText) else { onToast?(L("Genişlik ve yükseklik sayı olmalı", "Width and height must be numbers")); return }
        if w == origW && h == origH { onToast?(L("Ölçüler zaten aynı", "The size is already the same")); return }
        guard needLibrary({ [weak self] in self?.runImageResize() }), ensureWritable() else { return }
        let png = ["png", "tif", "tiff", "gif", "bmp"].contains(f.pathExtension.lowercased())
        let out = MagicEngine.uniqueURL(dir: saveDir, base: base(f), suffix: "-\(w)x\(h)", ext: png ? "png" : "jpg")
        work(L("Pikseller değiştiriliyor…", "Changing pixels…"), out: out, args: ["imgr", f.path, out.path, String(w), String(h)],
             verb: L("Yeniden boyutlandı", "Resized"), old: MagicEngine.size(f), shrinks: true, mustShrink: false)
    }

    func widthEdited(_ s: String) {
        guard keepRatio, origW > 0, let w = Int(s), w > 0 else { return }
        let h = String(max(1, Int((Double(w) * Double(origH) / Double(origW)).rounded())))
        if h != hText { hText = h }
    }
    func heightEdited(_ s: String) {
        guard keepRatio, origH > 0, let h = Int(s), h > 0 else { return }
        let w = String(max(1, Int((Double(h) * Double(origW) / Double(origH)).rounded())))
        if w != wText { wText = w }
    }

    // MARK: Belge sıkıştırma

    func runDocCompress(strong: Bool = false) {
        guard needLibrary({ [weak self] in self?.runDocCompress(strong: strong) }) else { return }
        guard let f = file, ensureWritable() else { return }
        let ext = f.pathExtension.lowercased()
        let out = MagicEngine.uniqueURL(dir: saveDir, base: base(f), suffix: "-kucuk", ext: ext)
        let op = ext == "pdf" ? (strong ? "pdfs" : "pdfl") : "ooxml"
        work(strong ? L("Sayfalar sıkıştırılıyor…", "Compressing pages…") : L("Belge sıkıştırılıyor…", "Compressing document…"), out: out, args: [op, f.path, out.path], verb: L("Küçüldü", "Shrunk"), old: MagicEngine.size(f))
    }

    // MARK: Sayfa seçimi

    func openSelection() {
        guard let f = file else { return }
        closeSelection()
        let k = kind
        let conv = MagicEngine.converterApp(k).flatMap { MagicEngine.installed($0.bundle) ? $0.name : nil } ?? (k == .word ? "native" : "")
        progress = k == .pdf ? L("Sayfalar hazırlanıyor…", "Preparing pages…") : conv == "native" ? L("Belge PDF'e çevriliyor…", "Converting document to PDF…") : L("\(conv) belgeyi PDF'e çeviriyor… (ilk seferde izin sorabilir)", "\(conv) is converting the document to PDF… (may ask for permission the first time)")
        page = .working
        task = Task { @MainActor [weak self] in
            do {
                var pdfURL = f
                if k != .pdf {
                    guard !conv.isEmpty else { throw MagicError(L("Bu biçim PDF'e çevrilemedi.", "This format could not be converted to PDF.")) }
                    let tmp = MagicEngine.newTemp("pdf")
                    _ = try await MagicWorker.run(["conv", f.path, tmp.path, conv])
                    pdfURL = tmp
                }
                guard let s = self, !Task.isCancelled else { return }
                s.progress = L("Sayfalar hazırlanıyor…", "Preparing pages…")
                let dir = MagicEngine.newTemp(); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                s.thumbDir = dir
                let lines = try await MagicWorker.run(["thumbs", pdfURL.path, dir.path])
                guard !Task.isCancelled else { return }
                let parts = (lines.first { $0.hasPrefix("PAGES ") } ?? "PAGES 0 0").split(separator: " ")
                s.pageCount = Int(parts[1]) ?? 0; s.shownPages = parts.count > 2 ? Int(parts[2]) ?? 0 : s.pageCount
                guard s.pageCount > 0 else { throw MagicError(L("Belgede sayfa bulunamadı.", "No pages found in the document.")) }
                s.selPDF = pdfURL
                s.page = .docSelect
            } catch let e as MagicError { if !Task.isCancelled { self?.fail(e.msg) } }
            catch { self?.fail(L("Beklenmeyen hata: \(error.localizedDescription)", "Unexpected error: \(error.localizedDescription)")) }
        }
    }

    func thumb(_ i: Int) -> NSImage? {
        if let c = thumbs.object(forKey: NSNumber(value: i)) { return c }
        guard let d = thumbDir, let img = NSImage(contentsOf: d.appendingPathComponent("\(i).png")) else { return nil }
        img.size = NSSize(width: img.size.width / 2, height: img.size.height / 2)
        thumbs.setObject(img, forKey: NSNumber(value: i))
        return img
    }

    func exportSelection() {
        guard needLibrary({ [weak self] in self?.exportSelection() }) else { return }
        guard let f = file, let src = selPDF, !picked.isEmpty, ensureWritable() else { if picked.isEmpty { onToast?(L("Önce sayfa seç", "Select pages first")) }; return }
        let pages = picked.sorted()
        let out = MagicEngine.uniqueURL(dir: saveDir, base: base(f), suffix: "-secim", ext: "pdf")
        work(L("PDF oluşturuluyor…", "Creating PDF…"), out: out, args: ["extract", src.path, out.path, pages.map(String.init).joined(separator: ",")],
             verb: "\(pages.count) sayfa PDF oldu", old: MagicEngine.size(f), shrinks: false, mustShrink: false)
    }

    func reveal() { if let u = resultURL { NSWorkspace.shared.activateFileViewerSelecting([u]) } }
}
