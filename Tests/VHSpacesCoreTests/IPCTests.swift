import Foundation
import Testing

@testable import VHSpacesCore

/// A short unique socket path in the user's temporary directory.
private func temporarySocket() -> String {
    NSTemporaryDirectory() + "vhs-\(UUID().uuidString.prefix(8)).sock"
}

/// Run a blocking client call on a GCD thread, like a separate process would. Not in a Task:
/// blocking reads on Swift's small cooperative pool can starve the server's handler tasks.
private func blocking<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global().async { continuation.resume(with: Result { try body() }) }
    }
}

private func send(_ request: IPCRequest, to path: String) async throws -> IPCResponse {
    try await blocking { try IPCClient.send(request, to: path, timeoutSeconds: 5) }
}

private let echo: IPCServer.Handler = { request in
    .success(.string("\(request.command) \(request.args.joined(separator: " "))"))
}

@Suite("IPC")
struct IPCTests {
    @Test("a request reaches the handler and its answer comes back")
    func roundTrip() async throws {
        let path = temporarySocket()
        let server = IPCServer(path: path, handler: echo)
        try server.start()
        defer { server.stop() }
        let response = try await send(IPCRequest(command: "hello", args: ["a", "b"]), to: path)
        #expect(response == .success(.string("hello a b")))
    }

    @Test("several clients at once each get their own answer")
    func concurrentClients() async throws {
        let path = temporarySocket()
        let server = IPCServer(path: path, handler: echo)
        try server.start()
        defer { server.stop() }
        try await withThrowingTaskGroup(of: (Int, IPCResponse).self) { group in
            for index in 0..<20 {
                group.addTask { (index, try await send(IPCRequest(command: "n\(index)"), to: path)) }
            }
            for try await (index, response) in group {
                #expect(response.result == .string("n\(index) "))
            }
        }
    }

    @Test("no app running gives a clear error")
    func notRunning() async {
        let path = temporarySocket()
        await #expect(throws: IPCError.notRunning(path: path)) {
            try await send(IPCRequest(command: "ping"), to: path)
        }
        #expect(IPCError.notRunning(path: path).description.contains("not running"))
    }

    @Test("only the current user can connect: the socket has mode 0600")
    func permissions() throws {
        let path = temporarySocket()
        let server = IPCServer(path: path, handler: echo)
        try server.start()
        defer { server.stop() }
        var info = stat()
        #expect(lstat(path, &info) == 0)
        #expect(info.st_mode & S_IFMT == S_IFSOCK)
        #expect(info.st_mode & 0o777 == 0o600)
    }

    @Test("a socket left by a crashed instance is replaced")
    func staleSocket() async throws {
        let path = temporarySocket()
        // Bind a socket and close it without removing the file, like a crash would.
        let fd = try IPCSocket.makeSocket()
        let address = try IPCSocket.address(path)
        #expect(IPCSocket.withSockaddr(address) { bind(fd, $0, $1) } == 0)
        close(fd)
        #expect(FileManager.default.fileExists(atPath: path))

        let server = IPCServer(path: path, handler: echo)
        try server.start()
        defer { server.stop() }
        #expect(try await send(IPCRequest(command: "x"), to: path).ok)
    }

    @Test("a second instance refuses to start while the first one answers")
    func secondInstance() throws {
        let path = temporarySocket()
        let first = IPCServer(path: path, handler: echo)
        try first.start()
        defer { first.stop() }
        let second = IPCServer(path: path, handler: echo)
        #expect(throws: IPCError.alreadyRunning(path: path)) { try second.start() }
        #expect(FileManager.default.fileExists(atPath: path), "the first instance keeps its socket")
    }

    @Test("stop removes the socket file")
    func stopRemovesSocket() throws {
        let path = temporarySocket()
        let server = IPCServer(path: path, handler: echo)
        try server.start()
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test("a malformed request gets an error answer, not a hang")
    func malformedRequest() async throws {
        let path = temporarySocket()
        let server = IPCServer(path: path, handler: echo)
        try server.start()
        defer { server.stop() }
        let line = try await blocking {
            try IPCClient.exchange(Data("not json\n".utf8), with: path, timeoutSeconds: 5)
        }
        let response = try JSONDecoder().decode(IPCResponse.self, from: line)
        #expect(!response.ok)
        #expect(response.error?.contains("invalid message") == true)
    }

    @Test("socket paths that do not fit are rejected")
    func pathTooLong() {
        let path = "/tmp/" + String(repeating: "x", count: 200)
        #expect(throws: IPCError.pathTooLong(path)) { try IPCSocket.address(path) }
    }

    @Test("the socket path is per user, VHSPACES_SOCKET overrides it")
    func defaultPath() {
        let path = IPCSocket.defaultPath(environment: [:])
        #expect(path.hasSuffix("/vhspaces-\(getuid()).sock"))
        #expect(path.hasPrefix(IPCSocket.userTemporaryDirectory()))
        #expect(IPCSocket.defaultPath(environment: ["VHSPACES_SOCKET": "/tmp/x.sock"]) == "/tmp/x.sock")
    }

    @Test("JSON values survive a round trip")
    func jsonValue() throws {
        let value = JSONValue.object([
            "n": .number(249), "s": .string("a/b"), "b": .bool(true), "z": .null,
            "a": .array([.number(1.5), .object([:])]),
        ])
        let data = try JSONEncoder().encode(value)
        #expect(try JSONDecoder().decode(JSONValue.self, from: data) == value)
        #expect(try JSONValue(encoding: WindowID(7)) == .number(7))
        #expect(value.prettyPrinted.contains(#""s" : "a/b""#))
    }
}
