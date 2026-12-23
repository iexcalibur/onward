import Foundation

/// A resume for one job, as the AI wrote it.
public struct ResumeDraft: Codable, Equatable, Sendable {
    public struct Role: Codable, Equatable, Sendable { public var title: String, company: String, period: String, place: String?, bullets: [String] }
    public struct Group: Codable, Equatable, Sendable { public var name: String, items: [String] }
    public struct Part: Codable, Equatable, Sendable { public var title: String, lines: [String] }
    public var name: String, headline: String?, contact: [String], summary: String?
    public var skills: [Group], experience: [Role], education: [String], other: [Part]?
}

/// Holds a tailored resume against the person's own. It may choose, order and reword; it may not add facts.
/// Catches made-up employers, titles, dates, numbers, skills and named tools. It cannot judge every wording,
/// so the person still reads the PDF.
public enum TailorCheck {
    static func plain(_ text: String) -> String {
        var t = text.lowercased()
        for (from, to) in [("’", "'"), ("‘", "'"), ("—", "-"), ("–", "-"), ("‑", "-"), ("“", "\""), ("”", "\""), ("\u{00a0}", " "), ("\u{00ad}", "")] { t = t.replacingOccurrences(of: from, with: to) }
        return t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).replacingOccurrences(of: #" ?- ?"#, with: "-", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
    /// Whole words only, so "Go" is not found in "Google".
    static func holds(_ source: String, _ wanted: String) -> Bool {
        let w = plain(wanted)
        return w.isEmpty || source.range(of: #"(?<![a-z0-9])"# + NSRegularExpression.escapedPattern(for: w) + #"(?![a-z0-9])"#, options: .regularExpression) != nil
    }
    private static func all(_ pattern: String, _ text: String) -> [String] {
        guard let r = try? NSRegularExpression(pattern: pattern) else { return [] }
        return r.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }
    static func numbers(_ text: String) -> Set<String> { Set(all(#"\d[\d,.]*"#, text).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",.")).replacingOccurrences(of: ",", with: "") }) }
    /// Names inside a sentence: "Kubernetes", "AWS", "LangGraph". A sentence's first word is skipped unless it holds a later capital.
    static func names(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: ".!?:;\n")).flatMap { sentence -> [String] in
            all(#"[A-Za-z][A-Za-z0-9+#]*"#, sentence).enumerated().compactMap { i, word in
                guard word.count > 1, word.dropFirst().contains(where: \.isUppercase) || (i > 0 && word.first!.isUppercase) else { return nil }
                return word
            }
        }
    }
    public static let dates = #"(?i)(?:(?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]* ?'?\d{2,4}|\d{4})-(?:present|now|current|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]* ?'?\d{2,4}|\d{4})"#

    public static func problems(_ d: ResumeDraft, source raw: String) -> [String] {
        let source = plain(raw), known = numbers(source)
        var out: [String] = []
        func must(_ what: String, _ value: String) { if !holds(source, value) { out.append("\(what) “\(value)” is not in the resume.") } }
        must("Name", d.name)
        if let h = d.headline { must("Headline", h) }
        d.contact.forEach { must("Contact detail", $0) }
        d.skills.flatMap(\.items).forEach { must("Skill", $0) }
        d.education.forEach { line in
            let missing = names(line).filter { !holds(source, $0) } + numbers(line).subtracting(known)
            if !missing.isEmpty { out.append("Education has something that is not in the resume: \(missing.joined(separator: ", "))") }
        }
        if d.experience.isEmpty { out.append("Experience is empty.") }
        for r in d.experience { must("Job title", r.title); must("Company", r.company); must("Dates", r.period); if let p = r.place { must("Place", p) } }
        for text in [d.summary ?? ""] + d.experience.flatMap(\.bullets) + (d.other ?? []).flatMap { [$0.title] + $0.lines } {
            let new = numbers(text).subtracting(known).sorted()
            if !new.isEmpty { out.append("New number \(new.joined(separator: ", ")) in: “\(text.prefix(90))”") }
            let odd = names(text).filter { !holds(source, $0) && !($0.hasSuffix("s") && holds(source, String($0.dropLast()))) }
            if !odd.isEmpty { out.append("\(Array(Set(odd)).sorted().joined(separator: ", ")) is not in the resume, in: “\(text.prefix(90))”") }
        }
        let kept = d.experience.map { plain($0.period) }
        let lost = Set(all(dates, source)).filter { range in !kept.contains { $0.contains(range) } }
        if !lost.isEmpty { out.append("Every job must stay. Missing the one dated \(lost.sorted().joined(separator: ", ")).") }
        return out
    }
}
