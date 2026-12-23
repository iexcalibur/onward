import AppKit
import OnwardKit
import UniformTypeIdentifiers

/// The saved jobs and the resume files, on this Mac only.
@MainActor
final class Library: ObservableObject {
    @Published private(set) var jobs: [SavedJob] = []
    @Published private(set) var resumes: [String] = []
    @Published private(set) var tailored: [String] = []
    @Published private(set) var applications: [Application] = []
    @Published private(set) var answers: [SavedAnswer] = []
    @Published var problem: String?
    private let jobsFile = OnwardPaths.home.appendingPathComponent("jobs.json")
    private let folder = OnwardPaths.home.appendingPathComponent("Resumes", isDirectory: true)

    init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: OnwardPaths.home.path)
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent(Self.made), withIntermediateDirectories: true)
        jobs = load(jobsFile); applications = load(home("applications.json")); answers = load(home("answers.json"))
        look()
    }
    private func home(_ name: String) -> URL { OnwardPaths.home.appendingPathComponent(name) }
    private func load<T: Decodable>(_ file: URL) -> [T] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        if let read = try? JSONDecoder().decode([T].self, from: data) { return read }
        // Never write over a file that could not be read.
        try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970))"))
        problem = "\(file.lastPathComponent) could not be read. The old file was kept."
        return []
    }

    // MARK: Applications and answers

    func job(_ address: String) -> SavedJob? { BrowserAddress.web(address).flatMap { url in jobs.first { $0.id == Jobs.key(url) } } }
    func set(_ job: SavedJob, _ status: Application.Status, resume: String? = nil, note: String) throws {
        var all = applications, app = all.first { $0.id == job.id } ?? Application(id: job.id, status: status)
        all.removeAll { $0.id == job.id }
        app.status = status; app.resume = resume ?? app.resume
        if !note.isEmpty { app.notes.append(Application.Note(date: Date(), text: String(note.prefix(1000)))) }
        all.insert(app, at: 0)
        try JSONEncoder().encode(all).write(to: home("applications.json"), options: .atomic)
        applications = all
    }
    func removeApplication(_ app: Application) {
        let all = applications.filter { $0.id != app.id }
        do { try JSONEncoder().encode(all).write(to: home("applications.json"), options: .atomic); applications = all } catch { problem = "The application could not be removed." }
    }
    func answer(_ question: String) -> SavedAnswer? { answers.first { $0.id == SavedAnswer.key(question) } }
    /// An empty answer takes the question away.
    func keep(_ a: SavedAnswer) {
        let all = answers.filter { $0.id != a.id } + (a.answer.isEmpty ? [] : [a])
        do { try JSONEncoder().encode(all).write(to: home("answers.json"), options: .atomic); answers = all } catch { problem = "The answer could not be saved." }
    }

    // MARK: Jobs

    func add(_ new: [SavedJob]) throws -> Int {
        let merged = Jobs.merge(new, into: jobs)
        try write(merged.all)
        return merged.added
    }
    func shortlist(_ job: inout SavedJob, fit: String?, why: String, gaps: String) throws {
        job.fit = fit; job.why = why; job.gaps = gaps.isEmpty ? nil : gaps
        try write(jobs.map { [job] in $0.id == job.id ? job : $0 })
    }
    func remove(_ job: SavedJob) { do { try write(jobs.filter { $0.id != job.id }) } catch { problem = "The job could not be removed." } }
    private func write(_ all: [SavedJob]) throws {
        try JSONEncoder().encode(all).write(to: jobsFile, options: .atomic)
        jobs = all
    }

    /// Also called before the list is used, so a file put in the folder by hand is seen.
    func look() {
        func files(_ at: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: at.path)) ?? []).filter { ["pdf", "doc", "docx"].contains(($0 as NSString).pathExtension.lowercased()) }.sorted() }
        resumes = files(folder)
        tailored = files(folder.appendingPathComponent(Self.made)).map { "\(Self.made)/\($0)" }
    }
    static let made = "Tailored"
    /// Keeps a resume made for a job. The person's own files are never written to.
    func keepTailored(_ data: Data, person: String, company: String) throws -> String {
        let safe = "\(person) - \(company)".components(separatedBy: CharacterSet(charactersIn: "/\\:\n\r\0")).joined(separator: " ").prefix(100)
        let name = "\(Self.made)/\(safe).pdf"
        try data.write(to: file(name), options: .atomic)
        look()
        return name
    }
    func addResume() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["pdf", "doc", "docx"].compactMap { UTType(filenameExtension: $0) }
        panel.message = "Choose the resume to keep in Onward"
        guard panel.runModal() == .OK, let from = panel.url else { return }
        let to = folder.appendingPathComponent(from.lastPathComponent)
        if FileManager.default.fileExists(atPath: to.path) { problem = "A resume with that name is already here. Remove it first."; return }
        do { try FileManager.default.copyItem(at: from, to: to) } catch { problem = "That file could not be copied." }
        look()
    }
    func file(_ name: String) -> URL { folder.appendingPathComponent(name) }
    func removeResume(_ name: String) { try? FileManager.default.trashItem(at: file(name), resultingItemURL: nil); look() }
}
