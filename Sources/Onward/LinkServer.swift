import Foundation
import OnwardKit

/// The door onward-mcp knocks on: a socket in Onward's own folder that only this user of the Mac can open.
final class LinkServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "onward.link", attributes: .concurrent)
    private let handle: @Sendable (Data) async -> Data

    init(_ handle: @escaping @Sendable (Data) async -> Data) { self.handle = handle }

    func start() -> Bool {
        signal(SIGPIPE, SIG_IGN)
        let path = OnwardPaths.socket
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        guard fd >= 0, path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { return false }
        unlink(path)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let bound = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else { close(fd); return false }
        Thread.detachNewThread { [self] in
            while true {
                let peer = accept(fd, nil, nil)
                if peer < 0 { if errno == EINTR || errno == ECONNABORTED { continue }; return }
                queue.async { self.serve(peer) }
            }
        }
        return true
    }

    private func serve(_ fd: Int32) {
        var user = uid_t(), group = gid_t()
        guard getpeereid(fd, &user, &group) == 0, user == getuid() else { close(fd); return }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 65536)
        while !data.contains(10), data.count < 4_000_000 {
            let n = Darwin.read(fd, &buffer, buffer.count)
            guard n > 0 else { close(fd); return }
            data.append(contentsOf: buffer[0..<n])
        }
        let request = data
        Task { [handle] in
            let answer = await handle(request)
            self.queue.async {
                let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                try? file.write(contentsOf: answer)
                try? file.close()
            }
        }
    }
}
