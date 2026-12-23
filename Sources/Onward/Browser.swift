// Based on Friday (Coucou), MIT License, Copyright (c) 2026 Louis Raillé. See CREDITS.md.
import AppKit
import Combine
import OnwardKit
@preconcurrency import WebKit

/// Why something on a page could not be done, in words Claude can act on.
struct PageProblem: Error { let text: String }

@MainActor
final class BrowserTab: NSObject, ObservableObject, Identifiable, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    static let world = WKContentWorld.world(name: "Onward")
    let id: Int
    @Published private(set) var title = ""
    @Published private(set) var url: URL?
    @Published private(set) var isLoading = false
    @Published private(set) var progress = 0.0
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var view: WKWebView?
    private(set) var failure: String?
    private var frames: [WKFrameInfo] = []
    private var shown: [WKFrameInfo] = []
    private var watching: [NSKeyValueObservation] = []
    private weak var browser: Browser?

    init(id: Int, browser: Browser, url: URL?) {
        self.id = id; self.browser = browser; self.url = url
        super.init()
    }

    var name: String { title.isEmpty ? BrowserAddress.name(url) : title }
    var host: String { (view?.url ?? url)?.host?.lowercased() ?? "" }

    // MARK: The page

    func wake() {
        guard view == nil, let url, let browser else { return }
        let made = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 800), configuration: prepared(browser.configuration()))
        attach(made)
        made.load(URLRequest(url: url))
    }
    func adopt(_ made: WKWebView) { attach(made) }

    func end() {
        guard let view else { return }
        watching = []
        view.stopLoading()
        view.configuration.userContentController.removeAllScriptMessageHandlers()
        view.navigationDelegate = nil
        view.uiDelegate = nil
        view.removeFromSuperview()
        self.view = nil
    }

    /// Gives the tab its own page script and its own ear for frames, also when a page opened it.
    /// It has to happen before the web view is made: the view keeps a copy of its configuration.
    func prepared(_ configuration: WKWebViewConfiguration) -> WKWebViewConfiguration {
        let content = WKUserContentController()
        content.addUserScript(WKUserScript(source: PageScript.source, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: Self.world))
        content.add(self, contentWorld: Self.world, name: "onwardFrame")
        configuration.userContentController = content
        return configuration
    }

    private func attach(_ made: WKWebView) {
        made.navigationDelegate = self
        made.uiDelegate = self
        made.allowsBackForwardNavigationGestures = true
        made.allowsMagnification = true
        let refresh: @Sendable () -> Void = { [weak self] in MainActor.assumeIsolated { self?.refresh() } }
        watching = [
            made.observe(\.title) { _, _ in refresh() }, made.observe(\.url) { _, _ in refresh() },
            made.observe(\.isLoading) { _, _ in refresh() }, made.observe(\.estimatedProgress) { _, _ in refresh() },
            made.observe(\.canGoBack) { _, _ in refresh() }, made.observe(\.canGoForward) { _, _ in refresh() },
        ]
        view = made
        refresh()
    }

    private func refresh() {
        guard let view else { return }
        if title != (view.title ?? "") { title = view.title ?? "" }
        if let now = view.url, now != url { url = now }
        if isLoading != view.isLoading { isLoading = view.isLoading }
        if progress != view.estimatedProgress { progress = view.estimatedProgress }
        if canGoBack != view.canGoBack { canGoBack = view.canGoBack }
        if canGoForward != view.canGoForward { canGoForward = view.canGoForward }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard !message.frameInfo.isMainFrame else { return }
        frames.append(message.frameInfo)
        if frames.count > 60 { frames.removeFirst(20) }
    }

    func load(_ target: URL) {
        url = target; title = ""; failure = nil
        if view == nil { wake() } else { view?.load(URLRequest(url: target)) }
    }
    func back() { view?.goBack() }
    func forward() { view?.goForward() }
    func reload() { if isLoading { view?.stopLoading() } else { view?.reload() } }

    // MARK: What Claude does

    /// Runs one of the page script's functions. A ref such as "f1-12" is control 12 of the first inner frame.
    func run(_ body: String, _ arguments: [String: Any] = [:], frame: WKFrameInfo? = nil) async throws -> Any? {
        guard let view else { throw PageProblem(text: "No page is open. Use open_page.") }
        // WebKit never answers for a frame that is gone, so every call has a limit.
        let limit: Double = frame == nil ? 12 : 3
        let answer: Result<Any?, Error> = await withCheckedContinuation { continuation in
            var waiting: CheckedContinuation<Result<Any?, Error>, Never>? = continuation
            func settle(_ r: Result<Any?, Error>) { let w = waiting; waiting = nil; w?.resume(returning: r) }
            view.callAsyncJavaScript(body, arguments: arguments, in: frame, in: Self.world) { result in settle(result.map { $0 }) }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(limit))
                settle(.failure(PageProblem(text: "The page did not answer in time. It may have moved on or be showing a message. Read it again before repeating anything.")))
            }
        }
        switch answer {
        case .success(let value): return value
        case .failure(let problem as PageProblem): throw problem
        case .failure(let error):
            let said = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
            throw PageProblem(text: said?.replacingOccurrences(of: "^Error: ", with: "", options: .regularExpression) ?? "The page changed or is not a web page. Read it again.")
        }
    }

    func target(_ ref: String) throws -> (frame: WKFrameInfo?, number: Int) {
        if let number = Int(ref) { return (nil, number) }
        let parts = ref.dropFirst().split(separator: "-")
        guard ref.hasPrefix("f"), parts.count == 2, let f = Int(parts[0]), let n = Int(parts[1]), shown.indices.contains(f - 1) else {
            throw PageProblem(text: "That is not a ref from the last read_page.")
        }
        return (shown[f - 1], n)
    }

    func about(_ ref: String) async throws -> Control {
        let t = try target(ref)
        guard let raw = try await run("return onward.about(ref)", ["ref": t.number], frame: t.frame) as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: raw.mapValues { value -> Any in
                  // Truths arrive as numbers.
                  value is String ? value : ((value as? NSNumber)?.boolValue ?? false)
              }), let control = try? JSONDecoder().decode(Control.self, from: data) else { throw PageProblem(text: "That control could not be read.") }
        return control
    }

    struct Reading { var title = "", url = "", text = "", signIn = false, challenge = false, below = 0 }

    func read() async throws -> Reading {
        guard let main = try await run("return onward.read()") as? [String: Any] else { throw PageProblem(text: "The page could not be read.") }
        var r = Reading(title: main["title"] as? String ?? "", url: main["url"] as? String ?? "", text: main["text"] as? String ?? "",
                        signIn: (main["signIn"] as? NSNumber)?.boolValue ?? false, below: (main["below"] as? NSNumber)?.intValue ?? 0)
        r.challenge = (try? await run("return onward.challenge()") as? NSNumber)?.boolValue ?? false
        shown = []
        var alive: [WKFrameInfo] = []
        for frame in frames {
            guard let inner = try? await run("return onward.read()", frame: frame) as? [String: Any] else { continue }
            alive.append(frame)
            guard shown.count < 8, (inner["width"] as? NSNumber)?.intValue ?? 0 >= 200, (inner["height"] as? NSNumber)?.intValue ?? 0 >= 100,
                  let text = inner["text"] as? String, text.count > 20 else { continue }
            shown.append(frame)
            if (inner["signIn"] as? NSNumber)?.boolValue ?? false { r.signIn = true }
            let marked = text.replacingOccurrences(of: #"\[(\d+) (?=[a-z]+ ")"#, with: "[f\(shown.count)-$1 ", options: .regularExpression)
            r.text += "\n\n--- Frame from \(BrowserAddress.name(URL(string: inner["url"] as? String ?? ""))) ---\n\(marked)"
        }
        frames = alive
        return r
    }

    /// Lobster's readings of the page and of its larger inner frames.
    func extract(_ view: String) async throws -> String {
        let scripts = ["markdown": LobsterScripts.markdown, "compact": LobsterScripts.compact, "semantic": LobsterScripts.semantic, "forms": LobsterScripts.forms]
        guard let script = scripts[view] else { throw PageProblem(text: "There is no such view.") }
        // What sits in a password field never leaves the page.
        let body = """
        const v = \(script.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: ";")));
        let t = typeof v === 'string' ? v : JSON.stringify(v, null, 1);
        for (const p of document.querySelectorAll('input[type=password]')) if (p.value) t = t.split(JSON.stringify(p.value).slice(1, -1)).join('(hidden)').split(p.value).join('(hidden)');
        return { text: t, big: innerWidth >= 200 && innerHeight >= 100 };
        """
        func one(_ frame: WKFrameInfo?) async throws -> (String, Bool) {
            let r = try await run(body, frame: frame) as? [String: Any] ?? [:]
            return (r["text"] as? String ?? "", (r["big"] as? NSNumber)?.boolValue ?? false)
        }
        var all = try await one(nil).0
        for frame in frames.suffix(20) {
            if let inner = try? await one(frame), inner.1, inner.0.count > 20 { all += "\n\n--- Inner frame ---\n\(inner.0)" }
        }
        return all
    }

    /// Until the page has loaded and had a moment to draw.
    func settle(_ least: Double = 0.7) async {
        try? await Task.sleep(for: .seconds(least))
        let until = Date().addingTimeInterval(25)
        while view?.isLoading ?? false, Date() < until { try? await Task.sleep(for: .milliseconds(80)) }
        try? await Task.sleep(for: .milliseconds(300))
    }

    func picture() async -> Data? {
        guard let view, view.bounds.width > 1 else { return nil }
        let settings = WKSnapshotConfiguration()
        settings.snapshotWidth = NSNumber(value: min(1100, Double(view.bounds.width)))
        guard let image = try? await view.takeSnapshot(configuration: settings), let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.7])
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.shouldPerformDownload { return .download }
        guard let scheme = action.request.url?.scheme?.lowercased() else { return .cancel }
        return ["https", "http", "about", "blob", "data"].contains(scheme) ? .allow : .cancel
    }
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        response.canShowMIMEType ? .allow : .download
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { failure = nil; frames = []; shown = [] }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { browser?.save(); browser?.keepSignIns() }
    private func note(_ error: Error) {
        // A load replaced by another, or turned into a download, is not a failure.
        let e = error as NSError
        if e.code != NSURLErrorCancelled && !(e.domain == "WebKitErrorDomain" && e.code == 102) { failure = e.localizedDescription }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { note(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { note(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    /// Files are saved only where the person says.
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (suggestedFilename as NSString).lastPathComponent
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        try? FileManager.default.removeItem(at: url)
        return url
    }

    // MARK: WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        browser?.open(from: configuration)
    }
    func webViewDidClose(_ webView: WKWebView) { browser?.close(self) }

    private func ask(_ message: String, cancel: Bool, field: NSTextField? = nil) async -> Bool {
        let alert = NSAlert()
        alert.messageText = BrowserAddress.name(url)
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if cancel { alert.addButton(withTitle: "Cancel") }
        alert.accessoryView = field
        guard let window = view?.window else { return false }
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async { _ = await ask(message, cancel: false) }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool { await ask(message, cancel: true) }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultText ?? ""
        return await ask(prompt, cancel: true, field: field) ? field.stringValue : nil
    }
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        guard let window = view?.window else { return nil }
        return await panel.beginSheetModal(for: window) == .OK ? panel.urls : nil
    }
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .prompt }
}

/// Onward's browser: tabs, and a store of its own for sign-ins, apart from Safari and Friday.
@MainActor
final class Browser: ObservableObject {
    private static let storeID = UUID(uuidString: "0E6A7C1B-52D4-4F0A-9C35-6A1B0D9E7701")!
    let store = OnwardPaths.checks == nil ? WKWebsiteDataStore(forIdentifier: storeID) : .nonPersistent()
    @Published private(set) var tabs: [BrowserTab] = []
    @Published private(set) var selectedID: Int?
    private var nextID = 1
    private let defaults = UserDefaults.standard

    var selected: BrowserTab? { tabs.first { $0.id == selectedID } }

    init() {
        guard OnwardPaths.checks == nil else { return }
        let kept = BrowserAddress.restored(addresses: defaults.array(forKey: "tabs"), front: defaults.object(forKey: "front"))
        tabs = kept.urls.map { make($0) }
        selectedID = tabs.indices.contains(kept.front) ? tabs[kept.front].id : tabs.first?.id
    }

    private func make(_ url: URL?) -> BrowserTab { defer { nextID += 1 }; return BrowserTab(id: nextID, browser: self, url: url) }

    func configuration() -> WKWebViewConfiguration {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = store
        let system = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        // The same engine as Safari, named the way sites expect it.
        c.applicationNameForUserAgent = "Version/\(system >= 26 ? system : system + 3).0 Safari/605.1.15"
        c.preferences.isElementFullscreenEnabled = true
        // Pages keep working while another section or window is in front.
        c.preferences.inactiveSchedulingPolicy = .none
        return c
    }

    func save() {
        guard OnwardPaths.checks == nil else { return }
        let front = tabs.firstIndex { $0.id == selectedID } ?? 0
        let kept = BrowserAddress.kept(addresses: tabs.map { $0.view?.url ?? $0.url }, front: front)
        defaults.set(kept.addresses, forKey: "tabs")
        defaults.set(kept.front, forKey: "front")
    }

    /// Many sites end a sign-in when the browser quits. Kept for 30 days instead, on this Mac only.
    func keepSignIns() {
        let jar = store.httpCookieStore
        jar.getAllCookies { cookies in
            for cookie in cookies where cookie.isSessionOnly {
                var kept = cookie.properties ?? [:]
                kept[.discard] = nil
                kept[.expires] = Date().addingTimeInterval(30 * 86400)
                if let made = HTTPCookie(properties: kept) { jar.setCookie(made) }
            }
        }
    }

    @discardableResult
    func open(_ url: URL? = nil) -> BrowserTab {
        let tab = make(url)
        tabs.append(tab)
        select(tab)
        return tab
    }
    func open(from configuration: WKWebViewConfiguration) -> WKWebView {
        let tab = make(nil)
        let made = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 800), configuration: tab.prepared(configuration))
        tab.adopt(made)
        tabs.append(tab)
        selectedID = tab.id
        return made
    }
    func select(_ tab: BrowserTab) { selectedID = tab.id; tab.wake(); save() }
    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        tab.end()
        tabs.remove(at: index)
        if selectedID == tab.id {
            selectedID = nil
            if let next = tabs.indices.contains(index) ? tabs[index] : tabs.last { select(next) }
        }
        save()
    }
    func forget() async {
        for tab in tabs { tab.end() }
        tabs = []; selectedID = nil
        save()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
}
