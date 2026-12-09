import Foundation

// Unix domain socket transport for the IPC protocol (see IPCMessages.swift).
//
// Only the current user can connect: the socket lives in the user's private temporary
// directory, has mode 0600, and the server checks the peer's user ID on every connection.

public enum IPCSocket {
    /// `$VHSPACES_SOCKET` if set, else `vhspaces-<uid>.sock` in the user's temporary directory.
    ///
    /// The directory comes from `confstr(_CS_DARWIN_USER_TEMP_DIR)`, the per-user folder that is
    /// also `$TMPDIR` in a normal session. Asking macOS directly gives the app and the CLI the
    /// same path even where `$TMPDIR` is unset or changed (SSH sessions, scripts).
    public static func defaultPath(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String {
        if let path = environment["VHSPACES_SOCKET"], !path.isEmpty {
            return path
        }
        return userTemporaryDirectory() + "vhspaces-\(getuid()).sock"
    }

    static func userTemporaryDirectory() -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let length = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard length > 1, length <= buffer.count else { return "/tmp/" }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        let path = String(decoding: bytes, as: UTF8.self)
        return path.hasSuffix("/") ? path : path + "/"
    }

    // MARK: - Shared helpers

    static func address(_ path: String) throws(IPCError) -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw .pathTooLong(path)
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }

    static func withSockaddr<T>(
        _ address: sockaddr_un, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T
    ) -> T {
        withUnsafePointer(to: address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    static func makeSocket() throws(IPCError) -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw .system(call: "socket", errno: errno) }
        var on: Int32 = 1
        // A peer that hangs up must not kill the process with SIGPIPE.
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    static func setTimeout(_ fd: Int32, seconds: Int) {
        var time = timeval(tv_sec: seconds, tv_usec: 0)
        let size = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &time, size)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &time, size)
    }

    /// Connect to `path`; nil if nothing listens there.
    static func connect(to path: String) throws(IPCError) -> Int32? {
        let address = try address(path)
        let fd = try makeSocket()
        let status = withSockaddr(address) { Darwin.connect(fd, $0, $1) }
        if status == 0 { return fd }
        let code = errno
        close(fd)
        if code == ENOENT || code == ECONNREFUSED { return nil }
        throw .system(call: "connect", errno: code)
    }

    static func writeAll(_ fd: Int32, _ data: Data) throws(IPCError) {
        var offset = 0
        while offset < data.count {
            let written = data.withUnsafeBytes { raw in
                write(fd, raw.baseAddress.map { $0 + offset }, raw.count - offset)
            }
            if written < 0 {
                if errno == EINTR { continue }
                throw .system(call: "write", errno: errno)
            }
            offset += written
        }
    }

    /// Read until a newline (not included) or the end of the stream.
    static func readLine(_ fd: Int32) throws(IPCError) -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                throw .system(call: "read", errno: errno)
            }
            if count == 0 { return data }
            if let newline = buffer[0..<count].firstIndex(of: 0x0A) {
                data.append(contentsOf: buffer[0..<newline])
                return data
            }
            data.append(contentsOf: buffer[0..<count])
            guard data.count <= IPCCoding.maxMessageSize else {
                throw .invalidMessage("message larger than \(IPCCoding.maxMessageSize) bytes")
            }
        }
    }
}

/// Splits what a socket sends into lines, keeping what follows a newline for the next one.
struct LineReader {
    let fd: Int32
    private var buffer = Data()

    init(fd: Int32) { self.fd = fd }

    /// The next line without its newline; nil at the end of the stream.
    mutating func next() throws(IPCError) -> Data? {
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            if let newline = buffer.firstIndex(of: 0x0A) {
                defer { buffer.removeSubrange(buffer.startIndex...newline) }
                return buffer[buffer.startIndex..<newline]
            }
            let count = read(fd, &chunk, chunk.count)
            if count < 0 {
                if errno == EINTR { continue }
                throw .system(call: "read", errno: errno)
            }
            if count == 0 { return buffer.isEmpty ? nil : buffer }
            buffer.append(contentsOf: chunk[0..<count])
            guard buffer.count <= IPCCoding.maxMessageSize else {
                throw .invalidMessage("message larger than \(IPCCoding.maxMessageSize) bytes")
            }
        }
    }
}

// MARK: - Client

public enum IPCClient {
    /// Send one request to the app and wait for its answer.
    public static func send(
        _ request: IPCRequest, to path: String = IPCSocket.defaultPath(), timeoutSeconds: Int = 10
    ) throws(IPCError) -> IPCResponse {
        try IPCCoding.decode(
            IPCResponse.self,
            from: exchange(IPCCoding.encodeLine(request), with: path, timeoutSeconds: timeoutSeconds))
    }

    /// Send a `subscribe` request and hand `onEvent` the current state, then every event, each a
    /// JSON object, until the app closes the connection (it quit). Throws if the app refused.
    public static func subscribe(
        _ request: IPCRequest, to path: String = IPCSocket.defaultPath(), onEvent: (JSONValue) -> Void
    ) throws(IPCError) {
        guard let fd = try IPCSocket.connect(to: path) else { throw .notRunning(path: path) }
        defer { close(fd) }
        IPCSocket.setTimeout(fd, seconds: 10)
        // Not shut down for writing: the app takes the end of the stream as the subscriber leaving.
        try IPCSocket.writeAll(fd, IPCCoding.encodeLine(request))
        var reader = LineReader(fd: fd)
        guard let first = try reader.next() else { throw .invalidMessage("empty answer") }
        let response = try IPCCoding.decode(IPCResponse.self, from: first)
        guard response.ok else { throw .refused(response.error ?? "subscribe failed") }
        if case .array(let state)? = response.result { state.forEach(onEvent) }
        IPCSocket.setTimeout(fd, seconds: 0)  // events may be minutes apart
        while let line = try reader.next() {
            onEvent(try IPCCoding.decode(JSONValue.self, from: line))
        }
    }

    /// Send raw bytes and return the raw answer line. `send` is the normal way; this exists so
    /// tests can send malformed requests.
    static func exchange(_ data: Data, with path: String, timeoutSeconds: Int) throws(IPCError) -> Data {
        guard let fd = try IPCSocket.connect(to: path) else { throw .notRunning(path: path) }
        defer { close(fd) }
        IPCSocket.setTimeout(fd, seconds: timeoutSeconds)
        try IPCSocket.writeAll(fd, data)
        shutdown(fd, SHUT_WR)
        let line = try IPCSocket.readLine(fd)
        guard !line.isEmpty else { throw .invalidMessage("empty answer") }
        return line
    }
}

// MARK: - Server

/// Accepts connections on the socket and answers each request with `handler`.
///
/// Connections are served off the main thread; `handler` decides where the work runs (the app
/// hops to the main actor). One request per connection.
public final class IPCServer: @unchecked Sendable {
    // @unchecked: the mutable state (`source`, `ownsSocket`) is only touched by start() and
    // stop(), which the owner calls from one thread (the main actor in the app). Connection
    // handling uses only its own file descriptor and the immutable `handler` and `path`.
    public typealias Handler = @Sendable (IPCRequest) async -> IPCResponse

    public let path: String
    private let handler: Handler
    private let queue = DispatchQueue(label: "com.vasylherman.vhspaces.ipc")
    private var source: (any DispatchSourceRead)?
    private var ownsSocket = false
    private let subscribers = Subscribers()

    /// Called with the number of `subscribe` connections when it changes, on any thread.
    public var onSubscribersChanged: (@Sendable (Int) -> Void)? {
        get { subscribers.onChange }
        set { subscribers.onChange = newValue }
    }

    /// Write an event to the `subscribe` connections that asked for it. From any thread.
    public func publish(_ event: SubscriptionEvent, _ payload: JSONValue) {
        subscribers.publish(event, payload)
    }

    public init(path: String = IPCSocket.defaultPath(), handler: @escaping Handler) {
        self.path = path
        self.handler = handler
    }

    deinit {
        stop()
    }

    /// Listen on the socket. A socket file left behind by a crashed instance is replaced;
    /// a running instance makes this fail with `.alreadyRunning`.
    public func start() throws(IPCError) {
        guard source == nil else { return }
        try removeStaleSocket()
        let address = try IPCSocket.address(path)
        let fd = try IPCSocket.makeSocket()
        let bound = IPCSocket.withSockaddr(address) { bind(fd, $0, $1) }
        guard bound == 0 else {
            let code = errno
            close(fd)
            throw .system(call: "bind", errno: code)
        }
        ownsSocket = true
        guard chmod(path, 0o600) == 0, listen(fd, 16) == 0 else {
            let code = errno
            close(fd)
            stop()
            throw .system(call: "listen", errno: code)
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        let handler = handler
        let subscribers = subscribers
        source.setEventHandler { Self.acceptAll(on: fd, handler: handler, subscribers: subscribers) }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    /// Stop listening and remove the socket file.
    public func stop() {
        subscribers.removeAll()
        source?.cancel()
        source = nil
        if ownsSocket {
            unlink(path)
            ownsSocket = false
        }
    }

    private func removeStaleSocket() throws(IPCError) {
        var info = stat()
        guard lstat(path, &info) == 0 else { return }  // nothing there
        if let fd = try IPCSocket.connect(to: path) {
            close(fd)
            throw .alreadyRunning(path: path)
        }
        guard (info.st_mode & S_IFMT) == S_IFSOCK else {
            throw .invalidMessage("\(path) exists and is not a socket")
        }
        unlink(path)
    }

    private static func acceptAll(on listener: Int32, handler: @escaping Handler, subscribers: Subscribers) {
        while true {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }  // EAGAIN: no more pending connections
            var uid: uid_t = 0
            var gid: gid_t = 0
            guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else {
                close(client)
                continue
            }
            _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
            var on: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            IPCSocket.setTimeout(client, seconds: 5)
            DispatchQueue.global().async {
                serve(client, handler: handler, subscribers: subscribers)
            }
        }
    }

    /// Read the request (blocking, with a timeout), let the handler answer, write it back. A
    /// `subscribe` the handler accepted keeps the connection open for the events.
    private static func serve(_ client: Int32, handler: @escaping Handler, subscribers: Subscribers) {
        let request: IPCRequest
        do {
            request = try IPCCoding.decode(IPCRequest.self, from: IPCSocket.readLine(client))
        } catch {
            respond(client, with: .failure(error.description))
            return
        }
        Task {
            let response = await handler(request)
            if request.command == "subscribe", response.ok,
                let events = SubscriptionEvent.parse(request.args)
            {
                let line = try? IPCCoding.encodeLine(response)
                guard let line, (try? IPCSocket.writeAll(client, line)) != nil else {
                    close(client)
                    return
                }
                subscribers.add(client, events: events)
                return
            }
            respond(client, with: response)
        }
    }

    private static func respond(_ client: Int32, with response: IPCResponse) {
        defer { close(client) }
        let line =
            (try? IPCCoding.encodeLine(response))
            ?? Data(#"{"ok":false,"error":"could not encode the response"}"#.utf8 + [0x0A])
        try? IPCSocket.writeAll(client, line)
    }
}
