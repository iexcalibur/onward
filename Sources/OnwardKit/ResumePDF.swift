import AppKit
import CoreText
import PDFKit

/// Pages with real text, which application systems can read, in the look of the person's own resume.
public enum ResumePDF {
    /// Lines that must not be the last on a page, headings with a line under them, and links.
    private static let stay = NSAttributedString.Key("onwardStay"), rule = NSAttributedString.Key("onwardRule"), goes = NSAttributedString.Key("onwardLink")

    private static func layout(_ d: ResumeDraft, _ s: ResumeStyle) -> NSAttributedString {
        let out = NSMutableAttributedString(), k = s.body / 11, width = s.page.width - s.left - s.right
        func font(_ size: CGFloat, _ bold: Bool) -> NSFont { NSFont(name: bold ? s.bold : s.font, size: size) ?? (bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)) }
        func words(_ t: String, size: CGFloat? = nil, bold: Bool = false) -> NSMutableAttributedString {
            NSMutableAttributedString(string: t.replacingOccurrences(of: "\n", with: " "), attributes: [.font: font(size ?? s.body, bold), .foregroundColor: NSColor.black])
        }
        /// Puts in bold what is bold in the person's own resume.
        func marked(_ t: String) -> NSMutableAttributedString {
            let w = words(t), text = w.string as NSString
            var taken = IndexSet()
            for phrase in s.phrases {
                guard let find = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: phrase) + "(?![\\p{L}\\p{N}])") else { continue }
                if let r = find.firstMatch(in: w.string, range: NSRange(location: 0, length: text.length))?.range, !taken.intersects(integersIn: r.lowerBound..<r.upperBound) {
                    w.addAttribute(.font, value: font(s.body, true), range: r); taken.insert(integersIn: r.lowerBound..<r.upperBound)
                }
            }
            return w
        }
        func add(_ line: NSMutableAttributedString, before: CGFloat = 0, after: CGFloat = 0, height: CGFloat? = nil, align: NSTextAlignment = .left, indent: CGFloat = 0, stay: Bool = false, rule: Bool = false) {
            let p = NSMutableParagraphStyle()
            p.paragraphSpacingBefore = before * k; p.paragraphSpacing = after * k; p.alignment = align
            p.minimumLineHeight = height ?? s.line; p.maximumLineHeight = height ?? s.line
            p.headIndent = indent; p.firstLineHeadIndent = max(0, indent - 11 * k)
            p.tabStops = [NSTextTab(textAlignment: indent > 0 ? .left : .right, location: indent > 0 ? indent : width)]
            line.append(NSAttributedString(string: "\n", attributes: [.font: font(s.body, false)]))
            line.addAttributes([.paragraphStyle: p, Self.stay: stay, Self.rule: rule], range: NSRange(location: 0, length: line.length))
            out.append(line)
        }
        func heading(_ t: String) { add(words(s.capitals ? t.uppercased() : t, bold: true), before: 5.6, after: 8.2, stay: true, rule: s.rules) }
        func bullet(_ t: String) { let b = words("•\t"); b.append(marked(t)); add(b, align: s.justified ? .justified : .left, indent: s.indent) }
        /// Text on the left with a place or date at the right edge.
        func sides(_ a: NSMutableAttributedString, _ b: String?) -> NSMutableAttributedString { if let b, !b.isEmpty { a.append(words("\t" + b)) }; return a }

        let top: NSTextAlignment = s.centered ? .center : .left
        add(words(d.name, size: s.name, bold: true), after: 2, height: s.name * 1.15, align: top)
        if let h = d.headline { add(words(h), after: 4.3, align: top) }
        let contact = words(""), own = s.words.lowercased() as NSString
        let items = d.contact.map { item -> (text: String, url: String?) in
            let url = item.contains("@") ? "mailto:" + item : item.range(of: #"^\+?[\d\s()-]{8,}$"#, options: .regularExpression) != nil ? "tel:" + item.filter { !$0.isWhitespace } : item.contains("/") ? (item.hasPrefix("http") ? item : "https://" + item) : nil
            let label = s.links[ResumeStyle.plain(item)]
            return (label ?? item.replacingOccurrences(of: #"^https?://(www\.)?|/$"#, with: "", options: .regularExpression), url)
        }
        func place(_ t: String) -> Int { own.range(of: t.lowercased()).location }
        for (n, item) in items.enumerated().sorted(by: { (place($0.element.text), $0.offset) < (place($1.element.text), $1.offset) }).map(\.element).enumerated() {
            if n > 0 { contact.append(words("  \(s.separator)  ")) }
            let w = words(item.text)
            if let url = item.url { w.addAttributes([.foregroundColor: s.link, Self.goes: url], range: NSRange(location: 0, length: w.length)) }
            contact.append(w)
        }
        add(contact, after: 0.5, align: top)
        for part in s.order {
            switch part {
            case "summary": if let t = d.summary, !t.isEmpty { heading("Summary"); add(marked(t), align: s.justified ? .justified : .left) }
            case "skills":
                guard !d.skills.isEmpty else { continue }
                heading("Skills")
                for group in d.skills { let line = words(group.name + (s.skillColon ? ":" : ""), bold: true); line.append(words((s.skillColon ? " " : "    ") + group.items.joined(separator: ", "))); add(line) }
            case "experience":
                heading("Experience")
                for (n, r) in d.experience.enumerated() {
                    add(sides(words(r.title, bold: true), r.period), before: n > 0 ? 2.8 : 0, stay: true)
                    add(sides(words(r.company), r.place), stay: !r.bullets.isEmpty)
                    r.bullets.forEach(bullet)
                }
            default:
                guard !d.education.isEmpty else { continue }
                heading("Education")
                for e in d.education {
                    let at = s.edge.filter { e.hasSuffix($0) && $0.count < e.count }.max { $0.count < $1.count }
                    add(sides(marked(at.map { String(e.dropLast($0.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ,")) } ?? e), at))
                }
            }
        }
        for part in d.other ?? [] { heading(part.title); part.lines.forEach(bullet) }
        return out
    }

    /// `like` is the resume to look like. A summary is left out when that one has none.
    public static func make(_ d: ResumeDraft, like file: URL? = nil) -> Data? {
        let data = NSMutableData(), s = ResumeStyle(like: file)
        var media = CGRect(origin: .zero, size: s.page)
        let foot = min(s.top, 36), box = CGRect(x: s.left, y: foot, width: s.page.width - s.left - s.right, height: s.page.height - s.top - foot)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &media, [kCGPDFContextTitle: "\(d.name) resume"] as CFDictionary) else { return nil }
        let text = layout(d, s), setter = CTFramesetterCreateWithAttributedString(text)
        let total = text.length
        var start = 0
        while start < total {
            let path = CGPath(rect: box, transform: nil)
            var length = CTFrameGetVisibleStringRange(CTFramesetterCreateFrame(setter, CFRange(location: start, length: 0), path, nil)).length
            guard length > 0 else { return nil }
            if start + length < total {
                let full = length
                while length > 0, text.attribute(stay, at: start + length - 1, effectiveRange: nil) as? Bool == true { length = (text.string as NSString).paragraphRange(for: NSRange(location: start + length - 1, length: 0)).location - start }
                if length <= 0 { length = full }
            }
            let frame = CTFramesetterCreateFrame(setter, CFRange(location: start, length: length), path, nil)
            context.beginPDFPage(nil)
            CTFrameDraw(frame, context)
            let lines = CTFrameGetLines(frame) as? [CTLine] ?? []
            var origins = [CGPoint](repeating: .zero, count: lines.count)
            CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
            for (line, at) in zip(lines, origins) {
                let y = box.minY + at.y
                for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
                    let has = CTRunGetAttributes(run) as NSDictionary
                    if has[rule] as? Bool == true { context.setFillColor(NSColor.black.cgColor); context.fill(CGRect(x: box.minX, y: y - 4, width: box.width, height: 0.75)) }
                    if let to = has[goes] as? String, let url = URL(string: to) {
                        let range = CTRunGetStringRange(run), x = CTLineGetOffsetForStringIndex(line, range.location, nil), end = CTLineGetOffsetForStringIndex(line, range.location + range.length, nil)
                        context.setURL(url as CFURL, for: CGRect(x: box.minX + at.x + x, y: y - 3, width: end - x, height: s.line))
                    }
                }
            }
            context.endPDFPage()
            start += length
        }
        context.closePDF()
        return data as Data
    }

    /// The words of a resume file, with the addresses its links point to.
    public static func text(of file: URL) -> String? {
        guard file.pathExtension.lowercased() == "pdf" else { return (try? NSAttributedString(url: file, options: [:], documentAttributes: nil))?.string }
        guard let pdf = PDFDocument(url: file), let text = pdf.string else { return nil }
        let links = (0..<pdf.pageCount).flatMap { pdf.page(at: $0)?.annotations ?? [] }.compactMap { $0.url?.absoluteString ?? ($0.action as? PDFActionURL)?.url?.absoluteString }
        return text + (links.isEmpty ? "" : "\nLinks in the file: " + NSOrderedSet(array: links).compactMap { $0 as? String }.joined(separator: " , "))
    }
}
