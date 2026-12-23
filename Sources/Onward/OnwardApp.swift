import AppKit
import OnwardKit
import SwiftUI
@preconcurrency import WebKit

@main
struct OnwardApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    var body: some Scene {
        Window("Onward", id: "main") {
            MainView(browser: delegate.browser, library: delegate.library, agent: delegate.agent, linked: delegate.linked)
                .frame(minWidth: 1040, minHeight: 640)
                .preferredColorScheme(.light)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

@MainActor
final class Delegate: NSObject, NSApplicationDelegate {
    let library = Library()
    let browser = Browser()
    lazy var agent = Agent(browser: browser, library: library)
    private(set) lazy var linked = server.start()
    private lazy var server = LinkServer { [weak self] data in await self?.agent.handle(data) ?? Data("{}".utf8) }

    func applicationDidFinishLaunching(_ notification: Notification) { _ = linked; NSApp.activate() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { browser.save(); unlink(OnwardPaths.socket) }
}

enum Look {
    static let ink = Color(red: 0.125, green: 0.12, blue: 0.14), heading = Color(red: 0.09, green: 0.063, blue: 0.31)
    static let muted = Color(red: 0.365, green: 0.345, blue: 0.43), accent = Color(red: 0.165, green: 0.133, blue: 0.85)
    static let line = Color(red: 0.235, green: 0.17, blue: 0.43).opacity(0.13)
    static let lilac = Color(red: 0.925, green: 0.9, blue: 1), rose = Color(red: 1, green: 0.935, blue: 0.965)
}

struct Backdrop: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.86, green: 0.83, blue: 0.95), Color(red: 0.97, green: 0.88, blue: 0.94), Color(red: 0.99, green: 0.96, blue: 0.93)], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
    }
}

struct PillButton: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium)).lineLimit(1)
            .foregroundStyle(primary ? .white : Look.ink).padding(.horizontal, 16).frame(height: 34)
            .background(Capsule().fill(primary ? Look.ink : .white)).overlay(Capsule().strokeBorder(primary ? .clear : Look.line))
            .opacity(configuration.isPressed ? 0.7 : 1).contentShape(Capsule())
    }
}
struct IconButton: View {
    let symbol: String, help: String; var enabled = true; let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 13, weight: .medium)).frame(width: 30, height: 30).background(Circle().fill(over && enabled ? .white : .clear)).contentShape(Circle()) }
            .buttonStyle(.plain).foregroundStyle(Look.ink).disabled(!enabled).opacity(enabled ? 1 : 0.35).onHover { over = $0 }.help(help).accessibilityLabel(help)
    }
}
extension View {
    func card() -> some View { padding(16).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.85))).overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white)) }
}

enum Section: String, CaseIterable { case browser = "Browser", jobs = "Jobs", applications = "Applied", resumes = "Resumes", answers = "Answers", connect = "Connect AI"
    var symbol: String { switch self { case .browser: "globe"; case .jobs: "briefcase"; case .applications: "paperplane"; case .resumes: "doc.text"; case .answers: "text.bubble"; case .connect: "link" } }
}

struct MainView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var library: Library
    @ObservedObject var agent: Agent
    let linked: Bool
    @State private var section = Section.browser

    var body: some View {
        HStack(spacing: 12) {
            rail
            // The browser stays in the window under the other sections, so the AI can keep working in it.
            ZStack {
                BrowserView(browser: browser).accessibilityHidden(section != .browser)
                if section != .browser {
                    Backdrop()
                    switch section {
                    case .jobs: JobsView(library: library) { url in browser.open(url); section = .browser }
                    case .applications: ApplicationsView(library: library) { url in browser.open(url); section = .browser }
                    case .answers: AnswersView(library: library)
                    case .connect: ConnectView(linked: linked)
                    default: ResumesView(library: library)
                    }
                }
            }
            .background(.white.opacity(0.6)).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
            AgentPanel(agent: agent, linked: linked).frame(width: 268)
        }
        .padding(12).padding(.top, 22).background(Backdrop()).ignoresSafeArea()
        .onChange(of: agent.question?.id) { _, now in if now != nil { section = .browser } }
        .alert("Onward", isPresented: Binding(get: { library.problem != nil }, set: { if !$0 { library.problem = nil } })) { Button("OK") {} } message: { Text(library.problem ?? "") }
    }

    private var rail: some View {
        VStack(spacing: 6) {
            Text("onward").font(.system(size: 15, weight: .semibold)).padding(.top, 20).padding(.bottom, 18)
            ForEach(Section.allCases, id: \.self) { item in
                Button { section = item } label: {
                    VStack(spacing: 5) { Image(systemName: item.symbol).font(.system(size: 19)); Text(item.rawValue).font(.system(size: 11)) }
                        .frame(width: 84, height: 58).foregroundStyle(.white.opacity(section == item ? 1 : 0.68))
                        .overlay(alignment: .leading) { if section == item { UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3).fill(.white).frame(width: 4, height: 34) } }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(section == item ? .isSelected : [])
            }
            Spacer()
        }
        .frame(width: 84).background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Look.ink)).foregroundStyle(.white)
    }
}

// MARK: The AI

struct AgentPanel: View {
    @ObservedObject var agent: Agent
    let linked: Bool
    @State private var words = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle().fill(agent.paused ? Color.orange : agent.working ? Look.accent : Color.green).frame(width: 9, height: 9)
                Text(agent.paused ? "The AI is paused" : agent.working ? "The AI is working" : "Ready for your AI").font(.system(size: 15, weight: .semibold)).foregroundStyle(Look.heading)
            }
            if !linked { Text("AI apps cannot reach Onward. Quit and open Onward again.").font(.system(size: 12)).foregroundStyle(.red) }
            if let q = agent.question {
                VStack(alignment: .leading, spacing: 10) {
                    Text(q.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Look.heading)
                    Text(q.detail).font(.system(size: 12.5)).foregroundStyle(Look.ink)
                    if q.kind == .fact { TextField("Your answer", text: $words, axis: .vertical).textFieldStyle(.plain).font(.system(size: 13)).padding(10).background(RoundedRectangle(cornerRadius: 12).fill(.white)).onSubmit { reply() } }
                    HStack {
                        Button(q.kind == .approval ? "Allow once" : q.kind == .fact ? "Save" : "Done") { if q.kind == .fact { reply() } else { agent.answer(.yes) } }.buttonStyle(PillButton(primary: true))
                        Button(q.kind == .approval ? "Don’t" : "Skip") { words = ""; agent.answer(.no) }.buttonStyle(PillButton())
                    }
                }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(14)
                    .background(RoundedRectangle(cornerRadius: 18).fill(LinearGradient(colors: [Color(red: 1, green: 0.95, blue: 0.86), Look.rose], startPoint: .topLeading, endPoint: .bottomTrailing)))
            }
            if agent.steps.isEmpty {
                Text("Sign in to a job site in the browser. Then ask your AI app to find jobs there. Each step shows here.").font(.system(size: 12.5)).foregroundStyle(Look.muted).fixedSize(horizontal: false, vertical: true)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        ForEach(agent.steps) { step in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: step.state == .done ? "checkmark.circle.fill" : step.state == .failed ? "exclamationmark.circle" : "circle.dotted").foregroundStyle(step.state == .done ? Look.accent : step.state == .failed ? .orange : Look.muted).font(.system(size: 11))
                                Text(step.text).font(.system(size: 12.5)).foregroundStyle(Look.ink)
                                Spacer(minLength: 0)
                            }.id(step.id)
                        }
                    }
                }.scrollIndicators(.never)
                    .onChange(of: agent.steps.last?.id) { _, id in if let id { scroll.scrollTo(id, anchor: .bottom) } }
            }
            if agent.paused { Button("Let the AI continue") { agent.resume() }.buttonStyle(PillButton(primary: true)) } else {
                Button { agent.stop() } label: { Label("Stop the AI", systemImage: "stop.fill") }.buttonStyle(PillButton(primary: agent.working))
            }
        }
        .padding(16).frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.62))).overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
        .onChange(of: agent.question?.id) { words = "" }
    }
    private func reply() {
        let said = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if !said.isEmpty { words = ""; agent.answer(.text(said)) }
    }
}

// MARK: Browser

struct BrowserView: View {
    @ObservedObject var browser: Browser
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ScrollView(.horizontal) { HStack(spacing: 4) { ForEach(browser.tabs) { TabPill(tab: $0, browser: browser) } } }.scrollIndicators(.never)
                IconButton(symbol: "plus", help: "New tab") { browser.open() }.keyboardShortcut("t", modifiers: .command)
            }.padding(.horizontal, 10).padding(.top, 8)
            if let tab = browser.selected { TabArea(tab: tab, browser: browser).id(tab.id) } else { SitePicker { browser.open($0) } }
        }
        .background(LinearGradient(colors: [Look.lilac, Look.rose], startPoint: .leading, endPoint: .trailing))
    }
}

private struct TabPill: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject var browser: Browser
    private var on: Bool { tab.id == browser.selectedID }
    var body: some View {
        HStack(spacing: 4) {
            Button { browser.select(tab) } label: { Text(tab.name.isEmpty ? "New tab" : tab.name).font(.system(size: 12.5, weight: on ? .semibold : .regular)).lineLimit(1).frame(maxWidth: 160, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
            Button { browser.close(tab) } label: { Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).frame(width: 18, height: 18).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(Look.muted).accessibilityLabel("Close tab")
        }.padding(.leading, 12).padding(.trailing, 5).frame(height: 30).background(Capsule().fill(on ? .white : .clear))
    }
}

private struct TabArea: View {
    @ObservedObject var tab: BrowserTab
    let browser: Browser
    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                IconButton(symbol: "chevron.left", help: "Back", enabled: tab.canGoBack) { tab.back() }.keyboardShortcut("[", modifiers: .command)
                IconButton(symbol: "chevron.right", help: "Forward", enabled: tab.canGoForward) { tab.forward() }.keyboardShortcut("]", modifiers: .command)
                IconButton(symbol: tab.isLoading ? "xmark" : "arrow.clockwise", help: tab.isLoading ? "Stop loading" : "Reload", enabled: tab.view != nil) { tab.reload() }.keyboardShortcut("r", modifiers: .command)
                TextField("Search or type an address", text: $draft).textFieldStyle(.plain).font(.system(size: 13)).focused($typing)
                    .onSubmit { if let url = BrowserAddress.resolve(draft) { typing = false; tab.load(url); draft = BrowserAddress.shown(url) } }
                    .padding(.horizontal, 14).frame(height: 32).background(Capsule().fill(.white)).overlay(Capsule().strokeBorder(typing ? Look.accent : Look.line)).padding(.leading, 6)
                Button("") { typing = true }.keyboardShortcut("l", modifiers: .command).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
            }.padding(.horizontal, 10).padding(.vertical, 8)
            GeometryReader { g in Rectangle().fill(tab.isLoading ? Look.accent : Look.line).frame(width: tab.isLoading ? g.size.width * max(0.05, tab.progress) : g.size.width) }.frame(height: tab.isLoading ? 2 : 1)
            if let failure = tab.failure, !tab.isLoading {
                VStack(spacing: 10) { Text("This page did not open").font(.system(size: 16, weight: .semibold)).foregroundStyle(Look.heading); Text(failure).font(.system(size: 13)).foregroundStyle(Look.muted); Button("Try again") { if let url = tab.url { tab.load(url) } }.buttonStyle(PillButton()) }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let view = tab.view { WebArea(view: view) } else if tab.url == nil { SitePicker { tab.load($0) } } else { Color.clear.onAppear { tab.wake() } }
        }
        .onAppear { draft = BrowserAddress.shown(tab.url) }
        .onChange(of: tab.url) { was, now in if !typing || draft == BrowserAddress.shown(was) { draft = BrowserAddress.shown(now) } }
        .onChange(of: typing) { _, now in if !now { draft = BrowserAddress.shown(tab.url) } }
    }
}

private struct WebArea: NSViewRepresentable {
    let view: WKWebView
    func makeNSView(context: Context) -> NSView { let v = NSView(); v.wantsLayer = true; v.layer?.masksToBounds = true; return v }
    func updateNSView(_ holder: NSView, context: Context) {
        guard view.superview !== holder else { return }
        holder.subviews.forEach { $0.removeFromSuperview() }
        view.frame = holder.bounds
        view.autoresizingMask = [.width, .height]
        holder.addSubview(view)
    }
}

private struct SitePicker: View {
    let go: (URL) -> Void
    private let sites = [("LinkedIn", "https://www.linkedin.com/login"), ("Naukri", "https://www.naukri.com/nlogin/login"), ("Wellfound", "https://wellfound.com/login"), ("Indeed", "https://in.indeed.com/")]
    var body: some View {
        VStack(spacing: 18) {
            Text("Sign in to your job sites").font(.system(size: 24, weight: .semibold)).foregroundStyle(Look.heading)
            Text("Onward remembers your sign-ins on this Mac. the AI does not see your passwords.").font(.system(size: 13.5)).foregroundStyle(Look.muted)
            HStack(spacing: 12) {
                ForEach(sites, id: \.0) { site in
                    Button { if let url = URL(string: site.1) { go(url) } } label: {
                        VStack(spacing: 10) {
                            Text(site.0.prefix(1)).font(.system(size: 18, weight: .semibold)).foregroundStyle(Look.heading).frame(width: 44, height: 44).background(Circle().fill(LinearGradient(colors: [Look.lilac, Look.rose], startPoint: .topLeading, endPoint: .bottomTrailing)))
                            Text(site.0).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Look.ink)
                        }.frame(width: 118, height: 112).background(RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.9))).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Jobs and resumes

struct JobsView: View {
    @ObservedObject var library: Library
    let open: (URL) -> Void
    @State private var chosen: String?
    @State private var everything = false
    private var picks: Int { library.jobs.count(where: \.shortlisted) }
    private var shown: [SavedJob] {
        let all = library.jobs.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element)
        return everything || picks == 0 ? all : all.filter(\.shortlisted)
    }
    private var job: SavedJob? { shown.first { $0.id == chosen } ?? shown.first }
    private func tag(_ job: SavedJob) -> some View {
        Text(job.fit == "strong" ? "Strong fit" : "Good fit").font(.system(size: 11, weight: .medium)).padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(job.fit == "strong" ? .white : Look.accent).background(Capsule().fill(job.fit == "strong" ? Look.accent : Look.accent.opacity(0.1)))
    }

    var body: some View {
        if library.jobs.isEmpty {
            VStack(spacing: 8) { Text("No jobs yet").font(.system(size: 18, weight: .semibold)).foregroundStyle(Look.heading); Text("Ask your AI to find jobs on a site you are signed in to. The ones it reads are kept here.").font(.system(size: 13)).foregroundStyle(Look.muted) }
        } else {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Jobs").font(.system(size: 22, weight: .semibold)).foregroundStyle(Look.ink).padding(18)
                    if picks > 0 {
                        HStack(spacing: 8) { Button("Shortlist \(picks)") { everything = false }.buttonStyle(PillButton(primary: !everything)); Button("All \(library.jobs.count)") { everything = true }.buttonStyle(PillButton(primary: everything)) }.padding(.horizontal, 18).padding(.bottom, 14)
                    }
                    ScrollView { LazyVStack(spacing: 0) { ForEach(shown) { item in
                        Button { chosen = item.id } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Look.heading)
                                Text(item.company).font(.system(size: 13))
                                Text([item.location, item.source].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(Look.muted)
                                if item.shortlisted { HStack(spacing: 8) { tag(item); if let pay = item.pay { Text(pay).font(.system(size: 12)).lineLimit(1) } }.padding(.top, 3) }
                            }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 13).background(item.id == job?.id ? .white : .clear).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider().padding(.horizontal, 18)
                    } } }
                }.frame(width: 310)
                Divider()
                if let job {
                    ScrollView { VStack(alignment: .leading, spacing: 16) {
                        HStack { if let url = URL(string: job.url) { Button("Open in browser") { open(url) }.buttonStyle(PillButton(primary: true)) }; Button("Remove") { library.remove(job) }.buttonStyle(PillButton()) }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(job.title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Look.heading)
                            Text(job.company).font(.system(size: 14))
                            Text([job.pay ?? "", job.location, job.posted, job.applyType == "easy" ? "Easy apply" : job.applyType == "multi" ? "Multi-stage" : ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 12.5)).foregroundStyle(Look.muted)
                        }
                        if let app = library.applications.first(where: { $0.id == job.id }) { Text("Application: \(app.status.label)").font(.system(size: 13, weight: .medium)).foregroundStyle(Look.accent) }
                        if job.shortlisted {
                            VStack(alignment: .leading, spacing: 10) {
                                tag(job)
                                if let why = job.why { Text("Why it fits").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.heading); Text(why).font(.system(size: 13)).lineSpacing(3) }
                                if let gaps = job.gaps { Text("Check first").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.heading); Text(gaps).font(.system(size: 13)).lineSpacing(3) }
                            }.frame(maxWidth: .infinity, alignment: .leading).card()
                        }
                        Text(job.description.isEmpty ? "The AI has not read the full description yet." : job.description).font(.system(size: 13)).lineSpacing(3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).card()
                    }.padding(20) }
                }
            }
        }
    }
}

struct ResumesView: View {
    @ObservedObject var library: Library
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("Resumes").font(.system(size: 22, weight: .semibold)).foregroundStyle(Look.ink); Spacer(); Button("Add a resume") { library.addResume() }.buttonStyle(PillButton(primary: true)) }
            Text("The AI can read and attach only the files listed here. It never changes your own.").font(.system(size: 13)).foregroundStyle(Look.muted)
            ForEach(library.resumes + library.tailored, id: \.self) { name in
                HStack { Image(systemName: "doc.text").foregroundStyle(Look.accent); VStack(alignment: .leading, spacing: 2) { Text((name as NSString).lastPathComponent).font(.system(size: 13.5, weight: .medium)); Text(name.hasPrefix(Library.made) ? "Made for one job" : "Yours").font(.system(size: 12)).foregroundStyle(Look.muted) }; Spacer(); Button("Open") { NSWorkspace.shared.open(library.file(name)) }.buttonStyle(PillButton()); Button("Move to Trash") { library.removeResume(name) }.buttonStyle(PillButton()) }.card()
            }
            Spacer()
        }.padding(20)
    }
}

// MARK: Applications

extension Application.Status {
    var label: String { switch self { case .preparing: "Preparing"; case .ready: "Ready to send"; case .needs_you: "Needs you"; case .applied: "Applied"; case .failed: "Did not go through" } }
}

struct Page<Content: View>: View {
    let title: String, text: String
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Look.ink)
            Text(text).font(.system(size: 13)).foregroundStyle(Look.muted)
            content
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading) }
    }
}

struct ApplicationsView: View {
    @ObservedObject var library: Library
    let open: (URL) -> Void
    var body: some View {
        Page(title: "Applications", text: library.applications.isEmpty ? "None yet. Ask your AI to apply to a job on your shortlist." : "Where each one stands. Nothing is sent without your yes.") {
            ForEach(library.applications) { app in
                let job = library.jobs.first { $0.id == app.id }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) { Text(job?.title ?? "Removed job").font(.system(size: 15, weight: .semibold)).foregroundStyle(Look.heading); Text(job?.company ?? app.id).font(.system(size: 13)) }
                        Spacer()
                        Text(app.status.label).font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 4).foregroundStyle(app.status == .applied ? .white : Look.accent).background(Capsule().fill(app.status == .applied ? Look.accent : Look.accent.opacity(0.1)))
                    }
                    ForEach(app.notes.suffix(6).indices, id: \.self) { i in Text("\(app.notes[i].date.formatted(date: .abbreviated, time: .shortened))  \(app.notes[i].text)").font(.system(size: 12.5)).foregroundStyle(Look.muted) }
                    HStack {
                        if let url = URL(string: job?.url ?? app.id) { Button("Open job") { open(url) }.buttonStyle(PillButton()) }
                        if let resume = app.resume { Button("Open resume") { NSWorkspace.shared.open(library.file(resume)) }.buttonStyle(PillButton()) }
                        if app.status != .applied, let job { Button("I applied") { do { try library.set(job, .applied, note: "You marked this as applied.") } catch { library.problem = "The change could not be saved." } }.buttonStyle(PillButton()) }
                        Button("Remove") { library.removeApplication(app) }.buttonStyle(PillButton())
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).card()
            }
        }
    }
}

struct AnswersView: View {
    @ObservedObject var library: Library
    var body: some View {
        Page(title: "Answers", text: library.answers.isEmpty ? "When a form needs a fact, such as your notice period, the AI asks you once. Your answers are kept here." : "The AI uses these in application forms, so you are asked once.") {
            ForEach(library.answers) { a in
                HStack(spacing: 12) { VStack(alignment: .leading, spacing: 4) { Text(a.question).font(.system(size: 12.5)).foregroundStyle(Look.muted); AnswerField(answer: a) { library.keep($0) } }; Button("Remove") { library.keep(SavedAnswer(question: a.question, answer: "")) }.buttonStyle(PillButton()) }.card()
            }
        }
    }
}
private struct AnswerField: View {
    let answer: SavedAnswer, save: (SavedAnswer) -> Void
    @State private var words = ""
    var body: some View {
        HStack {
            TextField("Answer", text: $words).textFieldStyle(.plain).font(.system(size: 14, weight: .medium)).onAppear { words = answer.answer }
            if words != answer.answer, !words.isEmpty { Button("Save") { save(SavedAnswer(question: answer.question, answer: words)) }.buttonStyle(PillButton(primary: true)) }
        }
    }
}

// MARK: Connecting an AI app

struct ConnectView: View {
    let linked: Bool
    @State private var copied = ""
    private var server: String { Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/onward-mcp").path }
    private var settings: String { "{\n  \"mcpServers\": {\n    \"onward\": { \"command\": \"\(server)\", \"args\": [] }\n  }\n}" }
    var body: some View {
        Page(title: "Connect your AI", text: "Onward has no AI of its own. Connect any AI app that can run an MCP server on this Mac. Do it once, then start a new chat in that app.") {
            option("Claude Code", "Run this in Terminal.", "claude mcp add --scope user onward -- \"\(server)\"")
            option("Codex (GPT)", "Run this in Terminal.", "codex mcp add onward -- \"\(server)\"")
            option("Claude app and others", "Add this to the app’s MCP settings.", settings)
            Text("The AI can use only this browser and what you keep in Onward. What it reads here is sent to the AI you connect.").font(.system(size: 13)).foregroundStyle(Look.muted)
        }
    }
    private func option(_ name: String, _ how: String, _ code: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack { VStack(alignment: .leading, spacing: 2) { Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Look.heading); Text(how).font(.system(size: 12.5)).foregroundStyle(Look.muted) }; Spacer()
                Button(copied == name ? "Copied" : "Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(code, forType: .string); copied = name }.buttonStyle(PillButton(primary: true)) }
            Text(code).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading).card()
    }
}
