import Foundation
import HardwareSensors

// One authenticated connection per Leaf process. The worker can only
// select the built-in presets. EOF (including a crash) releases manual mode.
enum FanPresetSocket {
    static let presets: [FanDrive] = [.system, .quiet, .balanced, .strong]
    static let failure = Int32(FW_FAN_WRITE)

    static func socketFD() -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var yes: Int32 = 1
        if fd >= 0 {
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4)
        }
        return fd
    }

    static func address(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { return -1 }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    static func receive(_ fd: Int32) -> UInt8? {
        var value: UInt8 = 0
        while true {
            let n = read(fd, &value, 1)
            if n == 1 { return value }
            if n >= 0 || errno != EINTR { return nil }
        }
    }

    static func serve(_ fd: Int32, apply: (Double) -> Int32) {
        var manual = false
        defer {
            if manual {
                for _ in 0..<3 {
                    if apply(-1) == 0 { break }
                    usleep(250_000)
                }
            }
        }
        while let index = receive(fd), Int(index) < presets.count {
            let drive = presets[Int(index)]
            var result = UInt8(clamping: apply(drive.fraction))

            manual = drive != .system || result != 0
            guard write(fd, &result, 1) == 1, result == 0 else { return }
        }
    }

    static func run(path: String, parent: pid_t) -> Int32 {
        let fd = socketFD()
        guard fd >= 0 else { return failure }
        defer { close(fd) }
        var peer: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        guard parent > 1, address(path, { connect(fd,$0,$1) }) == 0,
              getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &peer, &size) == 0, peer == parent else { return failure }
        serve(fd, apply: FanController.apply(fraction:))
        return 0
    }
}

actor FanPresetSession {
    private var channel: Int32 = -1
    deinit { if channel >= 0 { close(channel) } }

    func apply(_ drive: FanDrive) -> Int32 {
        guard let index = FanPresetSocket.presets.firstIndex(of: drive) else { return Int32(FW_FAN_INVALID) }
        if channel < 0 {
            let code = FanController.apply(fraction: drive.fraction)
            guard FanController.needsAdministrator(code) else { return code }
            let status = authorize()
            guard status == 0 else { return status }
        }
        var command = UInt8(index)
        var event = pollfd(fd: channel, events: Int16(POLLIN), revents: 0)
        if write(channel, &command, 1) == 1, poll(&event, 1, 5000) > 0,
           let result = FanPresetSocket.receive(channel) {
            if result == 0 { return 0 }
            close(channel)
            channel = -1
            return Int32(result)
        }
        close(channel)
        channel = -1
        return FanPresetSocket.failure
    }

    private func authorize() -> Int32 {
        let failure = FanPresetSocket.failure
        guard let exe = Bundle.main.executableURL else { return failure }
        let folder = "/private/tmp/leaf-fans-" + UUID().uuidString
        guard mkdir(folder, 0o700) == 0 else { return failure }
        let path = folder + "/control"
        defer { unlink(path); rmdir(folder) }
        let listener = FanPresetSocket.socketFD()
        guard listener >= 0 else { return failure }
        defer { close(listener) }
        guard FanPresetSocket.address(path, { bind(listener,$0,$1) }) == 0,
              listen(listener, 1) == 0 else { return failure }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", """
        on run argv
            try
                do shell script (quoted form of (item 1 of argv) & " --fan-preset-worker " & quoted form of (item 2 of argv) & " " & quoted form of (item 3 of argv)) with administrator privileges
            on error number n
                if n is -128 then return "cancelled"
            end try
        end run
        """, exe.path, path, String(getpid())]
        let output = Pipe()
        task.standardOutput = output
        do { try task.run() } catch { return failure }
        var event = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
        while task.isRunning {
            let n = poll(&event, 1, 200)
            if n == 0 || (n < 0 && errno == EINTR) { continue }
            guard n > 0 else { return failure }
            let fd = accept(listener, nil, nil)
            guard fd >= 0 else { return failure }
            var uid: uid_t = 1
            var gid: gid_t = 1
            guard getpeereid(fd, &uid, &gid) == 0, uid == 0 else { close(fd); continue }
            var yes: Int32 = 1
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4)
            channel = fd
            return 0
        }
        let response = output.fileHandleForReading.readDataToEndOfFile()
        return String(decoding: response, as: UTF8.self).contains("cancelled") ? FanController.cancelled : failure
    }
}
