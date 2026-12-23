import Foundation

public struct SavedJob: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String, company: String, location: String, source: String, url: String
    public var description: String, applyType: String, posted: String
    public var savedAt: Date
    /// Set when Claude compared the job with the resume. Missing in jobs saved before this existed.
    public var pay: String?, fit: String?, why: String?, gaps: String?
    public var shortlisted: Bool { fit != nil }
    /// Strong fits first, then good, then the rest.
    public var rank: Int { fit == "strong" ? 0 : fit == "good" ? 1 : 2 }
}

/// Where one application stands.
public struct Application: Codable, Identifiable, Equatable, Sendable {
    public enum Status: String, Codable, CaseIterable, Sendable { case preparing, ready, needs_you, applied, failed }
    public struct Note: Codable, Equatable, Sendable {
        public var date: Date, text: String
        public init(date: Date, text: String) { self.date = date; self.text = text }
    }
    public var id: String, status: Status, resume: String?, notes: [Note]
    public init(id: String, status: Status, resume: String? = nil, notes: [Note] = []) { self.id = id; self.status = status; self.resume = resume; self.notes = notes }
}

/// Something the person told Onward once for application forms.
public struct SavedAnswer: Codable, Identifiable, Equatable, Sendable {
    public var question: String, answer: String
    public var id: String { SavedAnswer.key(question) }
    public init(question: String, answer: String) { self.question = question; self.answer = answer }
    public static func key(_ q: String) -> String { q.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ") }
}

public enum OnwardPaths {
    /// Another folder for the checks, so they never touch the person's jobs, resumes or sign-ins.
    public static let checks = ProcessInfo.processInfo.environment["ONWARD_CHECKS"]
    public static var home: URL {
        if let checks { return URL(fileURLWithPath: checks, isDirectory: true) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Onward", isDirectory: true)
    }
    public static var socket: String { home.appendingPathComponent("onward.sock").path }
}

public enum Jobs {
    /// Reads what Claude sent. A job needs a title, a company and a web address.
    public static func parse(_ raw: Any?) -> (jobs: [SavedJob], skipped: Int) {
        let list = raw as? [[String: Any]] ?? []
        let jobs = list.prefix(100).compactMap { item -> SavedJob? in
            func text(_ key: String, _ limit: Int = 300) -> String {
                String((item[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
            }
            guard !text("title").isEmpty, !text("company").isEmpty, let url = BrowserAddress.web(text("url", 2000)) else { return nil }
            let host = BrowserAddress.name(url)
            func maybe(_ key: String) -> String? { text(key, 600).isEmpty ? nil : text(key, 600) }
            return SavedJob(id: key(url), title: text("title"), company: text("company"), location: text("location"),
                            source: host, url: url.absoluteString, description: text("description", 20000),
                            applyType: ["easy", "multi"].contains(text("apply_type")) ? text("apply_type") : "", posted: text("posted"), savedAt: Date(),
                            pay: maybe("pay"), fit: ["strong", "good"].contains(text("fit")) ? text("fit") : nil, why: maybe("why"), gaps: maybe("gaps"))
        }
        return (jobs, list.count - jobs.count)
    }

    /// The same posting opened from two places differs only in what follows "?", except where that names the job.
    public static func key(_ url: URL) -> String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        let kept = (parts.queryItems ?? []).filter { ["jk", "id", "jobid", "currentjobid", "gh_jid"].contains($0.name.lowercased()) }
        parts.queryItems = kept.isEmpty ? nil : kept
        parts.fragment = nil
        return parts.string ?? url.absoluteString
    }

    /// New jobs first; a job already kept is refreshed, never doubled, and an empty field does not erase a known one.
    public static func merge(_ new: [SavedJob], into old: [SavedJob]) -> (all: [SavedJob], added: Int) {
        var all = old, added: [SavedJob] = []
        for var job in new {
            if let i = all.firstIndex(where: { $0.id == job.id }) {
                let was = all[i]
                job.savedAt = was.savedAt
                if job.description.isEmpty { job.description = was.description }
                if job.location.isEmpty { job.location = was.location }
                if job.applyType.isEmpty { job.applyType = was.applyType }
                if job.posted.isEmpty { job.posted = was.posted }
                job.pay = job.pay ?? was.pay
                if job.fit == nil { job.fit = was.fit; job.why = was.why; job.gaps = was.gaps }
                all[i] = job
            } else if !added.contains(where: { $0.id == job.id }) { added.append(job) }
        }
        return (added + all, added.count)
    }
}
