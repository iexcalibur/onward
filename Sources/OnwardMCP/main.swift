import Foundation
import OnwardKit

// The MCP server: JSON-RPC, one message per line, on standard input and output. It holds no data and
// reaches no network. Each tool call goes to the running Onward app through a socket only this user can open.

setvbuf(stdout, nil, _IOLBF, 0)
signal(SIGPIPE, SIG_IGN)

func send(_ message: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: message), let line = String(data: data, encoding: .utf8) else { return }
    print(line)
}

func connectToApp() -> Int32? {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let path = OnwardPaths.socket
    guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { close(fd); return nil }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    let ok = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    guard ok == 0 else { close(fd); return nil }
    // Longer than Onward waits for the person, so only a stuck app reaches it.
    var limit = timeval(tv_sec: 240, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
    return fd
}

/// The app this server sits in. Opens it when it is not running.
func reachApp() -> Int32? {
    if let fd = connectToApp() { return fd }
    let app = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard app.pathExtension == "app" else { return nil }
    let open = Process()
    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    open.arguments = [app.path]
    open.standardOutput = FileHandle.nullDevice
    try? open.run()
    for _ in 0..<60 {
        usleep(250_000)
        if let fd = connectToApp() { return fd }
    }
    return nil
}

func call(_ name: String, _ arguments: [String: Any]) -> [String: Any] {
    func problem(_ text: String) -> [String: Any] { ["content": [["type": "text", "text": text]], "isError": true] }
    guard let fd = reachApp() else { return problem("Onward is not running and could not be opened. Ask the person to open Onward.") }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    guard var data = try? JSONSerialization.data(withJSONObject: ["tool": name, "arguments": arguments]) else { return problem("The request could not be read.") }
    data.append(10)
    do {
        try handle.write(contentsOf: data)
        guard let answer = try handle.readToEnd(), let result = try JSONSerialization.jsonObject(with: answer) as? [String: Any] else { return problem("Onward closed before it answered.") }
        return result
    } catch { return problem("The connection to Onward was lost.") }
}

while let line = readLine() {
    guard let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], let method = message["method"] as? String else { continue }
    guard let id = message["id"] else { continue } // a notification needs no answer
    let params = message["params"] as? [String: Any] ?? [:]
    func reply(_ result: [String: Any]) { send(["jsonrpc": "2.0", "id": id, "result": result]) }
    func fail(_ code: Int, _ text: String) { send(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": text] as [String: Any]]) }
    switch method {
    case "initialize":
        let known = ["2024-11-05", "2025-03-26", "2025-06-18"]
        let asked = params["protocolVersion"] as? String ?? ""
        reply(["protocolVersion": known.contains(asked) ? asked : "2025-06-18", "capabilities": ["tools": [String: Any](), "prompts": [String: Any]()],
               "serverInfo": ["name": "onward", "version": "0.2.0"], "instructions": Tools.instructions])
    case "ping": reply([:])
    case "tools/list": reply(["tools": Tools.all])
    case "prompts/list": reply(["prompts": Tools.prompts])
    case "prompts/get":
        guard let text = Tools.prompt(params["name"] as? String ?? "", params["arguments"] as? [String: String] ?? [:]) else { fail(-32602, "Unknown prompt"); continue }
        reply(["messages": [["role": "user", "content": ["type": "text", "text": text]] as [String: Any]]])
    case "tools/call":
        guard let name = params["name"] as? String, Tools.names.contains(name) else { fail(-32602, "Unknown tool"); continue }
        reply(call(name, params["arguments"] as? [String: Any] ?? [:]))
    default: fail(-32601, "Method not found")
    }
}
