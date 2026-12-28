import Darwin
import Foundation
import Testing
@testable import AgentStatusCore

@Test func serverAnswersHealthCheck() async throws {
    let server = try await RunningServer()
    #expect(try server.send("GET", "/v1/health").status == 200)
}

@Test func postedEventIsListedAndCanBeDeleted() async throws {
    let server = try await RunningServer()
    let now = Date().timeIntervalSince1970.rounded()
    let posted = try server.send("POST", "/v1/events", body: """
    {"session_id":"s 1","tool":"claude","cwd":"/tmp/project","state":"awaiting_input","timestamp":\(now),"process_id":123}
    """)
    #expect(posted.status == 202)

    let list = try server.send("GET", "/v1/sessions")
    let sessions = try AgentStatusJSON.makeDecoder().decode([AgentSession].self, from: list.body)
    #expect(sessions == [AgentSession(
        id: "s 1", tool: .claude, cwd: "/tmp/project", state: .awaitingInput,
        lastUpdated: Date(timeIntervalSince1970: now), processID: 123
    )])

    // The field names and Unix timestamps are the public API, whatever the Swift decoder accepts.
    let json = try #require(try JSONSerialization.jsonObject(with: list.body) as? [[String: Any]]).first
    #expect(json?["last_updated"] as? Double == now)
    #expect(json?["process_id"] as? Int == 123)

    #expect(try server.send("DELETE", "/v1/sessions/s%201").status == 204)
    #expect(try server.sessionIDs() == [])
}

@Test func sessionEndRemovesSession() async throws {
    let server = try await RunningServer()
    let event = #"{"session_id":"s1","tool":"claude","cwd":"/tmp/project","state":"finished","event":"EVENT"}"#
    _ = try server.send("POST", "/v1/events", body: event.replacingOccurrences(of: "EVENT", with: "stop"))
    #expect(try server.sessionIDs() == ["s1"])
    _ = try server.send("POST", "/v1/events", body: event.replacingOccurrences(of: "EVENT", with: "session_end"))
    #expect(try server.sessionIDs() == [])
}

@Test func postedUnixTimestampsExpireAfterAnHour() async throws {
    let server = try await RunningServer()
    let now = Date().timeIntervalSince1970
    for (id, age) in [("recent", 1_800.0), ("old", 7_200.0)] {
        let posted = try server.send("POST", "/v1/events", body: """
        {"session_id":"\(id)","tool":"claude","cwd":"/tmp/project","state":"running","timestamp":\(now - age)}
        """)
        #expect(posted.status == 202)
    }
    #expect(try server.sessionIDs() == ["recent"])
}

@Test(arguments: ["-5", "\(Int.max)", "abc"])
func invalidContentLengthIsRejectedWithoutCrashing(length: String) async throws {
    let server = try await RunningServer()
    let response = try server.sendRaw("POST /v1/events HTTP/1.1\r\nContent-Length: \(length)\r\n\r\n")
    #expect(response.status == 400)
    #expect(try server.send("GET", "/v1/health").status == 200)
}

@Test func serverIsReachableOnlyThroughLoopback() async throws {
    let server = try await RunningServer()
    #expect(canConnect(to: "127.0.0.1", port: server.port))
    for address in otherLocalAddresses() {
        #expect(!canConnect(to: address, port: server.port), "reachable on \(address)")
    }
}

// MARK: - Helpers

/// A server on a free port, so tests can run in parallel and beside a real AgentLight.
private final class RunningServer {
    private let server: AgentStatusHTTPServer
    var port: UInt16 { server.port }

    init() async throws {
        server = try AgentStatusHTTPServer(port: 0)
        server.start()
        for _ in 0..<500 where server.port == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(server.port != 0, "server did not start")
    }

    deinit { server.stop() }

    func send(_ method: String, _ path: String, body: String = "") throws -> Response {
        try sendRaw("\(method) \(path) HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)")
    }

    func sessionIDs() throws -> [String] {
        let body = try send("GET", "/v1/sessions").body
        return try AgentStatusJSON.makeDecoder().decode([AgentSession].self, from: body).map(\.id)
    }

    /// Uses a plain socket because URLSession refuses to send malformed requests.
    func sendRaw(_ request: String) throws -> Response {
        let descriptor = try #require(connectSocket(to: "127.0.0.1", port: port), "could not connect")
        defer { close(descriptor) }
        let bytes = Array(request.utf8)
        try #require(write(descriptor, bytes, bytes.count) == bytes.count)

        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 65_536)
        while case let count = read(descriptor, &chunk, chunk.count), count > 0 {
            data.append(contentsOf: chunk[..<count])
        }
        let headerEnd = try #require(data.range(of: Data("\r\n\r\n".utf8)), "no HTTP response")
        let statusLine = String(decoding: data[..<headerEnd.lowerBound], as: UTF8.self).split(separator: " ")
        return Response(status: try #require(Int(statusLine[1])), body: Data(data[headerEnd.upperBound...]))
    }
}

private struct Response {
    let status: Int
    let body: Data
}

private func canConnect(to host: String, port: UInt16) -> Bool {
    guard let descriptor = connectSocket(to: host, port: port) else { return false }
    close(descriptor)
    return true
}

private func connectSocket(to host: String, port: UInt16) -> Int32? {
    var hints = addrinfo()
    hints.ai_flags = AI_NUMERICHOST
    hints.ai_socktype = SOCK_STREAM
    var result: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(host, String(port), &hints, &result) == 0, let address = result?.pointee else { return nil }
    defer { freeaddrinfo(result) }

    let descriptor = socket(address.ai_family, address.ai_socktype, address.ai_protocol)
    guard descriptor >= 0 else { return nil }
    var timeout = timeval(tv_sec: 3, tv_usec: 0)
    setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    guard connect(descriptor, address.ai_addr, address.ai_addrlen) == 0 else {
        close(descriptor)
        return nil
    }
    return descriptor
}

/// IPv6 loopback plus this Mac's network IPv4 addresses, none of which the server should answer on.
private func otherLocalAddresses() -> [String] {
    var addresses = ["::1"]
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return addresses }
    defer { freeifaddrs(list) }
    for interface in sequence(first: list, next: { $0?.pointee.ifa_next }) {
        guard let interface = interface?.pointee, let address = interface.ifa_addr,
              address.pointee.sa_family == UInt8(AF_INET),
              interface.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
            addresses.append(host.withUnsafeBufferPointer { String(cString: $0.baseAddress!) })
        }
    }
    return addresses
}
