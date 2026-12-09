import Foundation

/// The open `subscribe` connections of an `IPCServer`.
///
/// Each one has its own serial queue, so a reader that falls behind holds up only itself: a write
/// that cannot finish within the socket's send timeout (5 seconds) drops that subscriber. One
/// that hangs up is dropped as soon as its socket reports the end.
final class Subscribers: @unchecked Sendable {
    // @unchecked: `connections` is only read and changed under `lock`; each connection's socket
    // is written only on its own queue.
    private struct Connection {
        let fd: Int32
        let events: Set<SubscriptionEvent>
        let queue: DispatchQueue
        let source: any DispatchSourceRead
    }

    private let lock = NSLock()
    private var connections: [Int32: Connection] = [:]
    /// Called with the number of subscribers after one comes or goes, on any thread.
    var onChange: (@Sendable (Int) -> Void)?

    /// Keep `fd` open and write it the events it asked for.
    func add(_ fd: Int32, events: Set<SubscriptionEvent>) {
        let queue = DispatchQueue(label: "com.vasylherman.vhspaces.subscriber")
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            // A subscriber only listens: anything readable is its end, or bytes to ignore.
            var buffer = [UInt8](repeating: 0, count: 256)
            if read(fd, &buffer, buffer.count) <= 0 { self?.remove(fd) }
        }
        source.setCancelHandler { close(fd) }
        let count = lock.withLock {
            connections[fd] = Connection(fd: fd, events: events, queue: queue, source: source)
            return connections.count
        }
        source.resume()
        onChange?(count)
    }

    /// Write `event` to every subscriber that asked for it.
    func publish(_ event: SubscriptionEvent, _ payload: JSONValue) {
        guard let line = try? IPCCoding.encodeLine(payload) else { return }
        let targets = lock.withLock { connections.values.filter { $0.events.contains(event) } }
        for connection in targets {
            connection.queue.async { [weak self] in
                do throws(IPCError) {
                    try IPCSocket.writeAll(connection.fd, line)
                } catch {
                    self?.remove(connection.fd)
                }
            }
        }
    }

    /// Drop every subscriber, closing its connection: their CLIs end.
    func removeAll() {
        let all = lock.withLock {
            defer { connections = [:] }
            return Array(connections.values)
        }
        for connection in all { connection.source.cancel() }
        if !all.isEmpty { onChange?(0) }
    }

    private func remove(_ fd: Int32) {
        let (removed, count) = lock.withLock { (connections.removeValue(forKey: fd), connections.count) }
        guard let removed else { return }  // already gone
        removed.source.cancel()
        onChange?(count)
    }
}
