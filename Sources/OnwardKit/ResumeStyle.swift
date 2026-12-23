import AppKit
import PDFKit

/// How the person's own resume looks, read from its PDF, so a tailored one looks the same.
/// It follows one-column resumes. Columns, photos and tables are not copied.
public struct ResumeStyle {
    var page = CGSize(width: 595.92, height: 841.92)
    var font = "TimesNewRomanPSMT", bold = "TimesNewRomanPS-BoldMT"
    var body: CGFloat = 11, name: CGFloat = 22, line: CGFloat = 12.4
    var left: CGFloat = 36, right: CGFloat = 36, top: CGFloat = 36, indent: CGFloat = 18
    var centered = true, justified = false, rules = true, capitals = true, summary = true, skillColon = false
    var separator = "◇", link = NSColor(white: 0, alpha: 1)
    /// Section names in their order, the phrases in bold, the short texts at the right edge, and the links' words by address.
    var order = ["skills", "experience", "education"], phrases: [String] = [], edge: [String] = [], links: [String: String] = [:], words = ""
    public private(set) var pages = 0

    public init(like file: URL?) {
        guard let file, file.pathExtension.lowercased() == "pdf", let pdf = PDFDocument(url: file), let first = pdf.page(at: 0) else { return }
        let media = first.bounds(for: .mediaBox)
        let lines = (first.selection(for: media)?.selectionsByLine() ?? []).compactMap { s -> (box: CGRect, text: String, size: CGFloat)? in
            let t = (s.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, let a = s.attributedString, a.length > 0 else { return nil }
            return (s.bounds(for: first), t, (a.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize ?? 0)
        }
        guard lines.count > 5, let head = lines.max(by: { $0.size < $1.size }) else { return }
        pages = pdf.pageCount; page = media.size; words = pdf.string ?? ""

        // Fonts: the one with most letters is the text; bold phrases are what stands out in it.
        let all = NSMutableAttributedString()
        for i in 0..<pdf.pageCount { if let a = pdf.page(at: i)?.attributedString { all.append(a); all.append(NSAttributedString(string: "\n")) } }
        var letters: [String: Int] = [:], sizes: [CGFloat: Int] = [:], runs: [String] = [], open = ""
        all.enumerateAttribute(.font, in: NSRange(location: 0, length: all.length)) { value, range, _ in
            guard let f = value as? NSFont else { return }
            let t = (all.string as NSString).substring(with: range)
            if Self.isBold(f) { open += t; return }
            if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { open += t; return }
            if !open.isEmpty { runs.append(open); open = "" }
            letters[f.fontName, default: 0] += t.count; sizes[f.pointSize, default: 0] += t.count
        }
        if !open.isEmpty { runs.append(open) }
        if let f = letters.max(by: { $0.value < $1.value })?.key, let real = NSFont(name: f, size: 11) {
            font = f; bold = NSFontManager.shared.convert(real, toHaveTrait: .boldFontMask).fontName
        }
        body = min(14, max(8, sizes.max { $0.value < $1.value }?.key ?? body)); name = min(36, max(body, head.size))
        skillColon = runs.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(":") }
        func tidy(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " .,;:")) }
        let plain = tidy(words)
        let whole = runs.flatMap { [$0] + ($0.contains("\n") ? $0.components(separatedBy: "\n") : []) }.map(tidy)
        phrases = Set(whole + whole.flatMap { $0.components(separatedBy: ", ").flatMap { $0.components(separatedBy: " + ") } }).filter { p in
            guard p.count > 1, p.count < 80 else { return false }
            // A plain word that is mostly not bold is not a key phrase.
            if !p.contains(" "), p == p.lowercased() { return plain.components(separatedBy: p).count - 1 <= whole.filter { $0.contains(p) }.count }
            return true
        }.sorted { ($0.count, $1) > ($1.count, $0) }

        // Places on the page.
        left = max(18, lines.map(\.box.minX).min()!); right = max(18, media.width - lines.map(\.box.maxX).max()!); top = max(18, media.height - head.box.maxY)
        centered = abs(head.box.midX - media.width / 2) < 12
        let steps = zip(lines, lines.dropFirst()).map { $0.box.minY - $1.box.minY }.filter { $0 >= body && $0 <= body * 1.32 }
        if steps.count > 4 { line = steps.reduce(0, +) / CGFloat(steps.count) }
        let inner = lines.filter { $0.box.minX > left + 6 && $0.box.minX < left + 45 }
        if let x = Dictionary(grouping: inner, by: { $0.box.minX.rounded() }).max(by: { $0.value.count < $1.value.count })?.key { indent = x - left }
        justified = inner.filter { abs($0.box.maxX - (media.width - right)) < 1 }.count > 2
        edge = Array(Set(lines.filter { $0.box.minX > media.width * 0.6 && abs($0.box.maxX - (media.width - right)) < 3 }.map(\.text)))

        // Sections.
        let known = ["summary": "summary|profile|professional summary|about", "skills": "skills|technical skills|key skills", "experience": "experience|work experience|professional experience|employment", "education": "education"]
        var found: [(name: String, line: (box: CGRect, text: String, size: CGFloat))] = []
        for i in 0..<pdf.pageCount {
            guard let p = pdf.page(at: i) else { continue }
            for s in p.selection(for: p.bounds(for: .mediaBox))?.selectionsByLine() ?? [] {
                let t = (s.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if let k = known.first(where: { t.range(of: "^(\($0.value)):?$", options: [.regularExpression, .caseInsensitive]) != nil })?.key, !found.contains(where: { $0.name == k }) { found.append((k, (i == 0 ? s.bounds(for: p) : .zero, t, 0))) }
            }
        }
        summary = found.contains { $0.name == "summary" }
        if !found.isEmpty { order = found.map(\.name); capitals = found.allSatisfy { $0.line.text == $0.line.text.uppercased() } }
        for k in ["skills", "experience", "education"] where !order.contains(k) { order.append(k) }

        // Links, and what only a picture of the page shows: lines under headings and the link colour.
        if let used = "◇⋄|•·".first(where: { c in lines.prefix(6).contains { $0.text.contains(" \(c) ") } }) { separator = String(used) }
        let zoom: CGFloat = 2
        let picture = first.thumbnail(of: CGSize(width: media.width * zoom, height: media.height * zoom), for: .mediaBox)
        let bits = picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
        func color(_ x: CGFloat, _ y: CGFloat) -> NSColor? {
            guard let bits else { return nil }
            let k = CGFloat(bits.pixelsWide) / media.width, px = Int(x * k), py = Int((media.height - y) * k)
            guard px >= 0, py >= 0, px < bits.pixelsWide, py < bits.pixelsHigh else { return nil }
            return bits.colorAt(x: px, y: py)?.usingColorSpace(.sRGB)
        }
        for note in first.annotations {
            guard let url = (note.url ?? (note.action as? PDFActionURL)?.url)?.absoluteString else { continue }
            let label = (first.selection(for: note.bounds)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty { links[Self.plain(url)] = label }
            var best: CGFloat = 0.35
            for x in stride(from: note.bounds.minX, to: note.bounds.maxX, by: 0.5) { for y in stride(from: note.bounds.minY, to: note.bounds.maxY, by: 0.5) {
                if let c = color(x, y), c.saturationComponent > best { best = c.saturationComponent; link = c }
            } }
        }
        if let h = found.first(where: { $0.line.box != .zero })?.line.box, bits != nil {
            rules = stride(from: h.minY - 7, to: h.minY + 4, by: 0.5).contains { y in
                let xs = Array(stride(from: left + 4, to: media.width - right - 4, by: 6))
                return xs.filter { (color($0, y)?.brightnessComponent ?? 1) < 0.75 }.count > xs.count * 9 / 10
            }
        }
    }

    static func isBold(_ f: NSFont) -> Bool { NSFontManager.shared.traits(of: f).contains(.boldFontMask) || f.fontName.lowercased().contains("bold") }
    static func plain(_ s: String) -> String { s.lowercased().replacingOccurrences(of: #"^(https?://(www\.)?|mailto:|tel:)|/$"#, with: "", options: .regularExpression) }
}
