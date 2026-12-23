import Foundation
import PDFKit
import Testing
@testable import OnwardKit

struct GuardTests {
    func press(_ label: String, kind: String = "button", submits: Bool = false, search: Bool = false, href: String = "", type: String = "", host: String = "example.com", password: Bool = false) -> ActionGuard.Verdict {
        ActionGuard.press(Control(kind: kind, label: label, type: type, href: href, submits: submits, search: search, passwordForm: password), host: host)
    }
    func refused(_ v: ActionGuard.Verdict) -> Bool { if case .refuse = v { true } else { false } }

    @Test func asksBeforeSending() {
        for label in ["Submit application", "Apply", "Apply now", "Send", "SUBMIT", "Post", "Connect", "Follow", "Withdraw", "Delete", "Accept all", "I'm interested"] { #expect(press(label) == .ask, "\(label)") }
        #expect(press("", submits: true) == .ask)
        #expect(press("Done", submits: true) == .ask)
        #expect(press("Submit application", host: "www.linkedin.com") == .ask)
        #expect(press("I agree to the terms", kind: "checkbox", type: "checkbox") == .ask)
        #expect(press("Submit", kind: "link", href: "https://x.test/send") == .ask)
        // Easy Apply opens a form on LinkedIn only; a look-alike host gets no pass.
        #expect(press("Easy Apply", host: "notlinkedin.com") == .ask)
    }
    @Test func worksAloneOnOrdinarySteps() {
        for label in ["Next", "Show more", "Save job", "Dismiss", "Full-time", "Apply filters"] { #expect(press(label) == .allow, "\(label)") }
        #expect(press("Next", submits: true) == .allow)
        #expect(press("Search", submits: true, search: true) == .allow)
        #expect(press("Easy Apply to Product Designer", host: "www.linkedin.com") == .allow)
        #expect(press("Apply for Designer", kind: "link", href: "https://x.test/job/1") == .allow)
        #expect(press("Remote", kind: "radio", type: "radio") == .allow)
    }
    @Test func leavesSignInAndSecretsToThePerson() {
        #expect(refused(press("Sign in")))
        #expect(refused(press("Continue with Google")))
        #expect(refused(press("Go", submits: true, password: true)))
        #expect(refused(press("I'm not a robot", kind: "checkbox", type: "checkbox")))
        #expect(refused(ActionGuard.fill(Control(type: "password"))))
        #expect(refused(ActionGuard.fill(Control(label: "Enter OTP"))))
        #expect(refused(ActionGuard.fill(Control(label: "PAN number"))))
        #expect(refused(ActionGuard.fill(Control(label: "Card", autocomplete: "cc-number"))))
        #expect(ActionGuard.fill(Control(label: "Company")) == .allow)
        #expect(ActionGuard.enter(Control(submits: true)) == .ask)
        #expect(ActionGuard.enter(Control(submits: true, search: true)) == .allow)
    }
    @Test func jobsAreKeptOnce() {
        let raw: [[String: Any]] = [
            ["title": "Designer", "company": "A", "url": "https://x.test/jobs/1?utm=9", "description": "Long"],
            ["title": "Designer", "company": "A", "url": "https://x.test/jobs/1#top"],
            ["title": "No address", "company": "B"], ["title": "Bad", "company": "B", "url": "javascript:alert(1)"],
            ["title": "Other", "company": "C", "url": "https://x.test/view?jk=2"], ["title": "Third", "company": "C", "url": "https://x.test/view?jk=3"],
        ]
        let read = Jobs.parse(raw)
        #expect(read.skipped == 2)
        let first = Jobs.merge(read.jobs, into: [])
        #expect(first.added == 3)
        let again = Jobs.merge(Jobs.parse([raw[1]]).jobs, into: first.all)
        #expect(again.added == 0 && again.all.count == 3)
        #expect(again.all.first { $0.id.hasSuffix("/1") }?.description == "Long")
    }
    @Test func shortlistSurvivesAnUpdateAndOldFilesOpen() throws {
        let url = "https://x.test/jobs/9"
        let first = Jobs.parse([["title": "AI", "company": "A", "url": url, "fit": "strong", "why": "W", "pay": "P"]]).jobs
        let again = Jobs.merge(Jobs.parse([["title": "AI", "company": "A", "url": url, "fit": "perfect"]]).jobs, into: first).all
        #expect(again[0].fit == "strong" && again[0].why == "W" && again[0].pay == "P")
        let old = #"[{"id":"a","title":"t","company":"c","location":"","source":"","url":"https://x.test","description":"","applyType":"","posted":"","savedAt":0}]"#
        #expect(try JSONDecoder().decode([SavedJob].self, from: Data(old.utf8))[0].shortlisted == false)
    }
}

struct TailorTests {
    let source = """
    Test Person
    Senior AI Engineer
    test@example.com ◇ Pune, India
    SKILLS Python, FastAPI, LangGraph, AWS Bedrock, Google Cloud
    Senior Engineer Jan ’26 — Present
    Made-up Labs Remote
    Built RAG search over 200 files with LangGraph on AWS.
    Engineer Mar '22 — Jul '23
    Sample Works Pune, India
    Wrote Python reports.
    BE in Electronics, Pune University
    """
    var good: ResumeDraft {
        ResumeDraft(name: "Test Person", headline: "Senior AI Engineer", contact: ["test@example.com", "Pune, India"], summary: "Engineer who builds RAG systems with LangGraph.", skills: [.init(name: "AI", items: ["LangGraph", "Python"])],
                    experience: [.init(title: "Senior Engineer", company: "Made-up Labs", period: "Jan '26 – Present", place: "Remote", bullets: ["Built RAG search over 200 files using LangGraph."]), .init(title: "Engineer", company: "Sample Works", period: "Mar '22 — Jul '23", place: nil, bullets: ["Wrote reports in Python."])],
                    education: ["BE in Electronics, Pune University"], other: nil)
    }
    @Test func trueResumePasses() { #expect(TailorCheck.problems(good, source: source) == []) }
    @Test func inventionsAreCaught() {
        func bad(_ change: (inout ResumeDraft) -> Void) -> Bool { var d = good; change(&d); return !TailorCheck.problems(d, source: source).isEmpty }
        #expect(bad { $0.experience[0].title = "Head of AI" })
        #expect(bad { $0.experience[0].company = "Bigger Labs" })
        #expect(bad { $0.experience[1].period = "Mar '20 — Jul '23" })
        #expect(bad { $0.experience[0].bullets = ["Cut costs by 40%."] })
        #expect(bad { $0.experience[0].bullets = ["Deployed models on Kubernetes."] })
        #expect(bad { $0.skills[0].items.append("Go") })
        #expect(bad { $0.contact.append("other@example.com") })
        #expect(bad { $0.education = ["MSc in Physics, Oxford"] })
        #expect(bad { $0.experience.removeLast() })
    }
    @Test func pdfHoldsItsWordsAndRunsOverPages() throws {
        var long = good
        long.experience[0].bullets = Array(repeating: "Built RAG search over 200 files using LangGraph.", count: 80)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("onward-\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        try #require(ResumePDF.make(long)).write(to: file)
        let text = try #require(ResumePDF.text(of: file))
        #expect(text.contains("Test Person") && text.contains("Pune University"))
        #expect(text.components(separatedBy: "Built RAG").count == 81)
        #expect(PDFDocument(url: file)?.pageCount == 3 || PDFDocument(url: file)?.pageCount == 2)
    }
    @Test func tailoredResumeKeepsTheLook() throws {
        let own = FileManager.default.temporaryDirectory.appendingPathComponent("onward-\(UUID()).pdf"), new = own.appendingPathExtension("2.pdf")
        defer { try? FileManager.default.removeItem(at: own); try? FileManager.default.removeItem(at: new) }
        var first = good; first.summary = nil
        try #require(ResumePDF.make(first)).write(to: own)
        try #require(ResumePDF.make(good, like: own)).write(to: new)
        let a = ResumeStyle(like: own), b = ResumeStyle(like: new)
        #expect(b.font == a.font && b.bold == a.bold && b.body == a.body && b.name == a.name && b.order == a.order && b.rules && b.capitals && b.centered)
        #expect(abs(a.left - b.left) < 1 && abs(a.line - b.line) < 0.5)
        #expect(ResumePDF.text(of: new)?.contains("SUMMARY") == false)
        // A bold degree right under the bold heading is still its own phrase.
        let words = NSMutableAttributedString(string: "Line one of plain text here\nLine two of plain text here\nLine three of plain text\nLine four of plain text\nLine five of plain text\n", attributes: [.font: NSFont(name: "TimesNewRomanPSMT", size: 11)!])
        words.append(NSAttributedString(string: "EDUCATION\nBE in Physics", attributes: [.font: NSFont(name: "TimesNewRomanPS-BoldMT", size: 11)!]))
        words.append(NSAttributedString(string: ", Pune University\n", attributes: [.font: NSFont(name: "TimesNewRomanPSMT", size: 11)!]))
        let data = NSMutableData(); var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let c = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        c.beginPDFPage(nil); CTFrameDraw(CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(words), CFRange(), CGPath(rect: box.insetBy(dx: 40, dy: 40), transform: nil), nil), c); c.endPDFPage(); c.closePDF()
        try (data as Data).write(to: own)
        #expect(ResumeStyle(like: own).phrases.contains("BE in Physics"))
    }
    @Test func naukriSaveAsks() { #expect(ActionGuard.press(Control(kind: "button", label: "Save"), host: "www.naukri.com") == .ask) }
}
