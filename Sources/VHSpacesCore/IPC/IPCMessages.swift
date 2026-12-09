import Foundation

// The IPC protocol between the `vhspaces` CLI and the app: over a Unix domain socket, the client
// sends one request as a single JSON line, the app answers with one JSON line and closes.
//
//   → {"command":"debug-state","args":[]}
//   ← {"ok":true,"result":{...}}
//   ← {"ok":false,"error":"unknown command 'foo'"}

public struct IPCRequest: Hashable, Sendable, Codable {
    public var command: String
    public var args: [String]

    public init(command: String, args: [String] = []) {
        self.command = command
        self.args = args
    }

    /// The request that runs `command` in the app: every word of it, options included.
    public init(_ command: Command) {
        self.init(command: command.name, args: Array(command.words.dropFirst()))
    }
}

public struct IPCResponse: Hashable, Sendable, Codable {
    public var ok: Bool
    public var result: JSONValue?
    public var error: String?

    public init(ok: Bool, result: JSONValue? = nil, error: String? = nil) {
        self.ok = ok
        self.result = result
        self.error = error
    }

    public static func success(_ result: JSONValue = .null) -> IPCResponse {
        IPCResponse(ok: true, result: result)
    }

    public static func failure(_ message: String) -> IPCResponse {
        IPCResponse(ok: false, error: message)
    }
}

public enum IPCError: Error, Hashable, Sendable, CustomStringConvertible {
    /// Nothing listens on the socket: the app is not running (or not in window manager mode).
    case notRunning(path: String)
    /// Another VHSpaces already answers on the socket.
    case alreadyRunning(path: String)
    /// The socket path does not fit into `sockaddr_un` (104 bytes on macOS).
    case pathTooLong(String)
    /// The other side sent something that is not a valid message.
    case invalidMessage(String)
    /// A system call failed.
    case system(call: String, errno: Int32)
    /// The app answered the request with an error.
    case refused(String)

    public var description: String {
        switch self {
        case .notRunning(let path): "VHSpaces is not running (nothing listens on \(path))"
        case .alreadyRunning(let path): "another VHSpaces is already running (it answers on \(path))"
        case .pathTooLong(let path): "socket path is too long: \(path)"
        case .invalidMessage(let reason): "invalid message: \(reason)"
        case .system(let call, let code): "\(call) failed: \(String(cString: strerror(code)))"
        case .refused(let reason): reason
        }
    }
}

/// JSON line encoding shared by both sides.
enum IPCCoding {
    /// Requests and responses larger than this are refused.
    static let maxMessageSize = 4 << 20

    static func encodeLine(_ value: some Encodable) throws(IPCError) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            var data = try encoder.encode(value)
            data.append(0x0A)
            return data
        } catch {
            throw .invalidMessage(String(describing: error))
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, from line: Data) throws(IPCError) -> T {
        do {
            return try JSONDecoder().decode(type, from: line)
        } catch {
            throw .invalidMessage("not a \(type) JSON object")
        }
    }
}
