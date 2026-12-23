import Foundation

/// What the page says about the thing Claude wants to press or fill in.
public struct Control: Codable, Equatable, Sendable {
    public var kind = "", label = "", text = "", type = "", autocomplete = "", href = ""
    public var submits = false, search = false, passwordForm = false
    public init(kind: String = "", label: String = "", text: String = "", type: String = "", autocomplete: String = "", href: String = "",
                submits: Bool = false, search: Bool = false, passwordForm: Bool = false) {
        self.kind = kind; self.label = label; self.text = text; self.type = type; self.autocomplete = autocomplete; self.href = href
        self.submits = submits; self.search = search; self.passwordForm = passwordForm
    }
    public var name: String { label.isEmpty ? text : label }
}

/// Decides what Claude may do alone, what needs the person's yes, and what only the person does.
/// Pure, so it is tested without a browser. When unsure about a form, it asks.
public enum ActionGuard {
    public enum Verdict: Equatable, Sendable { case allow, ask, refuse(String) }

    private static func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    public static func press(_ c: Control, host: String) -> Verdict {
        let words = "\(c.label) \(c.text)".trimmingCharacters(in: .whitespacesAndNewlines)
        if c.passwordForm && c.submits || has(#"^\s*(sign|log)\s?in\b|\b(continue|sign (in|up)|log in) with\b"#, words) {
            return .refuse("Signing in is for the person to do. Use ask_user and wait.")
        }
        if has(#"captcha|not a robot|verify (you|that you)"#, words) {
            return .refuse("Security checks are for the person to do. Use ask_user and wait.")
        }
        if c.type == "file" { return .refuse("Use attach_resume to add a file.") }
        if ["checkbox", "radio"].contains(c.type) || ["checkbox", "radio", "tab", "option", "switch"].contains(c.kind) {
            return has(#"\b(agree|consent|certify|accept|authori[sz]e|declare)\b"#, words) ? .ask : .allow
        }
        let goesToPage = c.kind == "link" && c.href.hasPrefix("http")
        // On Naukri the last "Save" of the questions sends the application.
        if (host == "naukri.com" || host.hasSuffix(".naukri.com")), has(#"^\s*save\s*$"#, words) { return .ask }
        let onlyFilters = has(#"\bfilters?\b"#, words)
        let opensForm = (host == "linkedin.com" || host.hasSuffix(".linkedin.com")) && has(#"^\s*easy apply\b"#, words)
        if !onlyFilters && !opensForm {
            if has(#"\b(submit|send|post|publish|confirm|pay|buy|purchase|checkout|subscribe|unsubscribe|delete|withdraw|connect|follow|unfollow|invite|accept|agree|sign up|register|create account)\b"#, words), !goesToPage { return .ask }
            if has(#"\b(delete|withdraw|unsubscribe|submit|pay)\b"#, words) { return .ask }
            if has(#"\b(apply|i'?m interested)\b"#, words), !goesToPage { return .ask }
        }
        if c.submits && !c.search && !onlyFilters && !opensForm && !has(#"^\s*(next|continue|back|previous|review|search|cancel|close)\b"#, words) { return .ask }
        return .allow
    }

    /// Enter in a field sends its form, so it counts as pressing that form's button.
    public static func enter(_ c: Control) -> Verdict {
        if c.passwordForm { return .refuse("Signing in is for the person to do. Use ask_user and wait.") }
        return c.submits && !c.search ? .ask : .allow
    }

    public static func fill(_ c: Control) -> Verdict {
        let words = "\(c.label) \(c.text)"
        if c.type == "password" || c.passwordForm || has(#"password|one-time-code|^cc-"#, c.autocomplete)
            || has(#"\b(password|passcode|otp|one[- ]time (code|password)|verification code|cvv|cvc|card number|aadhaa?r|pan (number|card)|passport|social security|ssn|bank account|ifsc)\b"#, words) {
            return .refuse("Passwords, codes, payment details and ID numbers are for the person to type. Use ask_user and wait.")
        }
        return .allow
    }
}
