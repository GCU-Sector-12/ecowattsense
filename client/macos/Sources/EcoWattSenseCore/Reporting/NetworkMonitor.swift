import Foundation
import Network

/// Tells the engine when the Mac gets or loses its network (Wi-Fi off, cable out, back again).
public protocol NetworkMonitor: Sendable {
    var isOnline: Bool { get }
    /// Yields every time the network goes up or down.
    func changes() -> AsyncStream<Bool>
}

/// Uses the system's own path monitor. It only talks to us when something changes, so it costs nothing in between.
public final class PathNetworkMonitor: NetworkMonitor, @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "uk.co.ecowattsense.network")
    private let lock = NSLock()
    private var online = true
    private var listeners: [UUID: AsyncStream<Bool>.Continuation] = [:]

    public init() {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.update(path.status == .satisfied)
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }

    public var isOnline: Bool {
        lock.lock()
        defer { lock.unlock() }
        return online
    }

    public func changes() -> AsyncStream<Bool> {
        AsyncStream { continuation in
            let id = UUID()
            lock.lock()
            listeners[id] = continuation
            lock.unlock()
            continuation.onTermination = { [weak self] _ in self?.removeListener(id) }
        }
    }

    private func update(_ isOnline: Bool) {
        lock.lock()
        let changed = online != isOnline
        online = isOnline
        let current = Array(listeners.values)
        lock.unlock()
        guard changed else { return }
        current.forEach { $0.yield(isOnline) }
    }

    private func removeListener(_ id: UUID) {
        lock.lock()
        listeners[id] = nil
        lock.unlock()
    }
}
