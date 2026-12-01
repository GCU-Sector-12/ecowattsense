import Foundation
import Network
import Testing
@testable import EcoWattSenseCore

// Tests of the listener on top of the rules. They use only the loopback interface and a free port that the system gives.

/// Sends a request over loopback with URLSession, no proxy and no cache.
private func get(_ port: UInt16, _ path: String = "/version", origin: String? = nil) async throws -> (Int, Data, HTTPURLResponse) {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.connectionProxyDictionary = [:]
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!)
    if let origin { request.setValue(origin, forHTTPHeaderField: "Origin") }
    let (data, response) = try await session.data(for: request)
    let http = try #require(response as? HTTPURLResponse)
    return (http.statusCode, data, http)
}

@Test func theServerAnswersOneRequestOverLoopbackAndStops() async throws {
    let server = try #require(await LocalVersionServer.start(port: 0, version: "9.8.7+build5"))
    let port = server.port

    let (status, data, http) = try await get(port, origin: "http://localhost:5173")
    server.stop()

    #expect(port != 0)
    #expect(status == 200)
    #expect(String(decoding: data, as: UTF8.self) == "{\"version\":\"9.8.7\"}")
    #expect(http.value(forHTTPHeaderField: "Access-Control-Allow-Origin") == "http://localhost:5173")
    #expect(http.value(forHTTPHeaderField: "Content-Type") == "application/json")
}

@Test func anUnknownPathIsAnEmpty404() async throws {
    let server = try #require(await LocalVersionServer.start(port: 0, version: "1.0"))
    defer { server.stop() }

    let (status, data, _) = try await get(server.port, "/other")

    #expect(status == 404)
    #expect(data.isEmpty)
}

@Test func aBusyPortIsSkippedAndCounted() async throws {
    let first = try #require(await LocalVersionServer.start(port: 0, version: "1.0"))
    defer { first.stop() }
    let before = LocalVersionServer.skippedStarts

    let second = await LocalVersionServer.start(port: first.port, version: "2.0")

    #expect(second == nil)
    #expect(LocalVersionServer.skippedStarts == before + 1)
}

@Test func aSilentConnectionDoesNotBlockTheNextRequest() async throws {
    let server = try #require(await LocalVersionServer.start(port: 0, version: "1.0", connectionTimeout: 0.3))
    defer { server.stop() }
    let silent = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: server.port)!, using: .tcp)
    silent.start(queue: .global())
    defer { silent.cancel() }

    let (status, _, _) = try await get(server.port)

    #expect(status == 200)
}

/// True for an IPv4 address that is not the loopback one.
private func isOtherIPv4(_ address: String) -> Bool {
    !address.contains(":") && !address.hasPrefix("127.") && !address.hasPrefix("0.")
}

/// The IPv4 address text of one interface entry, or nil for an entry of another kind.
private func ipv4Text(_ entry: ifaddrs) -> String? {
    guard let socket = entry.ifa_addr, socket.pointee.sa_family == UInt8(AF_INET) else { return nil }
    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    getnameinfo(socket, socklen_t(socket.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
    return String(cString: host)
}

/// An IPv4 address of this Mac that is not 127.0.0.1, or nil when the Mac has none. Reads the interface list
/// directly, because `Host.current().addresses` waits several seconds for name lookups.
private func otherAddressOfThisMac() -> String? {
    var first: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&first) == 0 else { return nil }
    defer { freeifaddrs(first) }
    let entries = sequence(first: first, next: { $0?.pointee.ifa_next }).compactMap { $0 }
    return entries.compactMap { ipv4Text($0.pointee) }.first(where: isOtherIPv4)
}

@Test func theServerListensOnLoopbackOnly() async throws {
    let server = try #require(await LocalVersionServer.start(port: 0, version: "1.0"))
    defer { server.stop() }
    guard let other = otherAddressOfThisMac() else { return }  // no other address: nothing to try

    let configuration = URLSessionConfiguration.ephemeral
    configuration.connectionProxyDictionary = [:]
    configuration.timeoutIntervalForRequest = 3
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    let url = URL(string: "http://\(other):\(server.port)/version")!

    let outcome = try? await session.data(from: url)

    #expect(outcome == nil)
}

@Test func afterStopThePortIsClosed() async throws {
    let server = try #require(await LocalVersionServer.start(port: 0, version: "1.0"))
    let port = server.port
    await server.stopAndWait()

    let again = await LocalVersionServer.start(port: port, version: "1.0")
    defer { again?.stop() }

    #expect(again != nil)
}
