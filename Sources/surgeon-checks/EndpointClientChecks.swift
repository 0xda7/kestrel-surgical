// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Darwin
import Foundation
@testable import SurgeonKit

// Mission 2.2 checks — the endpoint-client gate. The exit demo is
// "Test Connection green against the operator's engine," and the
// operator's engine on 127.0.0.1:8080 is DOWN today — so the gate
// proves the client against a CHECK-OWNED REAL mock loopback server
// spun up inside these checks (real TCP on 127.0.0.1, ephemeral port,
// recording every request it receives). Nothing is simulated, nothing
// is faked engine-up; the live demo against the operator's engine is
// DEFERRED and stated as such (STATUS.md, journal).
//
// - the chat call speaks the exact OpenAI /v1/chat/completions shape
//   (model, messages, temperature) and round-trips assistant content
//   from a standards-conformant answer;
// - EVERY network path routes through the existing loopback-only
//   validation seam: a battery of non-loopback hosts (LAN, internet,
//   DNS tricks, look-alikes, IPv6 forms) refuses pre-flight with the
//   seam's own sentence while the mock server records ZERO connections;
//   redirects are never followed (a 3xx is its own honest answer, one
//   request on the wire) and the session carries no proxy — no network
//   path around the seam exists;
// - the consent gate: no consent → no socket; a grant persists across
//   store instances; withdrawal blocks every future call;
// - every attempt commits a content-free audit entry — endpoint
//   host:port, model id, request/response byte counts measured on the
//   wire, outcome — and the byte-level proof reads the audit FILE's
//   raw bytes: the message content is provably absent from them;
// - honest errors: connection refused, non-200 (code named), malformed
//   body, and timeout each surface a DISTINCT sentence;
// - the provider pane drives this client (source-pinned; the app layer
//   performs no networking of its own) and offers the consent decision;
// - the 2.1 model seam stays empty: the client gains NO conformor
//   (augmentation is mission 2.3).
//
// All fixtures are synthetic (the fictional Dr. Synth convention).

/// The async→sync bridge's mailbox. File-scope because Swift refuses a
/// generic type nested inside a generic function.
private final class EndpointSyncBox<T>: @unchecked Sendable {
    var value: T?
}

extension SurgeonChecks {

    // MARK: - Fixtures

    private var endpointModelID: String { "kestrel-checks-model" }
    private var endpointUserContent: String {
        "Please summarize the operative course for the teaching file."
    }
    private var endpointAssistantContent: String {
        "LEFT carpal tunnel release, uncomplicated, discharged home."
    }
    /// The canned standards-conformant /v1/chat/completions answer the
    /// mock serves — plain words only, so hand-built JSON stays honest.
    private var endpointAssistantBody: String {
        "{\"choices\":[{\"index\":0,\"message\":{\"role\":\"assistant\",\"content\":\"\(endpointAssistantContent)\"},\"finish_reason\":\"stop\"}],\"created\":1769955000,\"model\":\"\(self.endpointModelID)\"}"
    }
    /// The canned OpenAI-compatible model list the mock serves for the
    /// probe (two models — the pane's count path has real data to read).
    private var endpointModelsBody: String {
        "{\"object\":\"list\",\"data\":[{\"id\":\"check-model-a\"},{\"id\":\"check-model-b\"}]}"
    }
    /// A fixed instant for audit entries — caller-supplied data, so the
    /// checks pin that the trail's bytes depend only on values.
    private var endpointFixedInstant: Date { Date(timeIntervalSince1970: 1_769_955_000) }

    /// The same wire body the client composes, rebuilt here to measure
    /// the exact request byte count independently of the client.
    private struct EndpointWireBody: Codable {
        let model: String
        let messages: [ChatMessage]
        let temperature: Double
    }

    private var endpointRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func endpointSource(_ relative: String) throws -> String {
        try String(contentsOf: endpointRepoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    /// Bridge an async client call into the synchronous check runner —
    /// a semaphore around one Task; CheckRunner's contract is untouched.
    private func syncAwait<T>(_ body: @escaping () async -> T) throws -> T {
        let box = EndpointSyncBox<T>()
        let semaphore = DispatchSemaphore(value: 0)
        Task {
            box.value = await body()
            semaphore.signal()
        }
        semaphore.wait()
        return try XCTUnwrap(box.value, "the async bridge must complete before returning")
    }

    /// A client wired exactly like the app wires it, but against a
    /// check-owned defaults suite, audit directory, and clock.
    private func makeEndpointClient(endpoint: String,
                                    defaults: UserDefaults,
                                    auditDir: URL,
                                    configuration: EndpointClient.Configuration = .standard) -> EndpointClient {
        EndpointClient(
            endpoint: endpoint,
            defaults: defaults,
            audit: AuditLogStore(directory: auditDir),
            now: { self.endpointFixedInstant },
            configuration: configuration)
    }

    // MARK: - The check-owned mock loopback server

    /// A REAL HTTP server bound to 127.0.0.1 on an ephemeral port. The
    /// client under test opens real TCP connections to it; the server
    /// records every request it receives (method, path, headers, raw
    /// body bytes) and answers exactly what the check configured. The
    /// gate never touches the operator's engine (down today on
    /// 127.0.0.1:8080) and never fakes engine-up.
    private final class MockLoopbackServer {
        struct Request {
            let method: String
            let path: String
            let headers: [String: String]
            let body: Data
        }

        struct Response {
            let status: String
            let headers: [(String, String)]
            let body: Data

            /// 200 with a JSON body — the standards-conformant shape.
            static func okJSON(_ json: String) -> Response {
                Response(status: "200 OK",
                         headers: [("Content-Type", "application/json")],
                         body: Data(json.utf8))
            }

            /// A hard server error — honest non-200 territory.
            static func internalError() -> Response {
                Response(status: "500 Internal Server Error", headers: [], body: Data("engine offline".utf8))
            }

            /// 200 with a body that is not an OpenAI completion.
            static func garbage() -> Response {
                Response(status: "200 OK",
                         headers: [("Content-Type", "text/plain")],
                         body: Data("this is not json at all".utf8))
            }

            /// A 3xx — the escape a redirect would offer. Never followed.
            static func redirect(to location: String) -> Response {
                Response(status: "301 Moved Permanently",
                         headers: [("Location", location)],
                         body: Data())
            }
        }

        /// nil means: accept the connection, record the request, and
        /// answer nothing — the silent-endpoint shape that runs out the
        /// client's clock.
        typealias Handler = (Request) -> Response?

        private let lock = NSLock()
        private var recordedRequests: [Request] = []
        private var recordedConnections = 0
        private var listenerFD: Int32 = -1
        private var stopped = false
        private let serveQueue = DispatchQueue(label: "kestrel-checks.mock-loopback")
        let port: UInt16
        let handler: Handler

        init(handler: @escaping Handler) throws {
            self.handler = handler

            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else {
                throw CheckAssertionError(message: "mock server: socket() failed: \(String(cString: strerror(errno)))")
            }
            var yes: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

            var addr = sockaddr_in()
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = 0 // ephemeral — the check never competes for 8080
            addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
            let bound = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard bound == 0, listen(fd, 8) == 0 else {
                let reason = String(cString: strerror(errno))
                close(fd)
                throw CheckAssertionError(message: "mock server: bind/listen failed: \(reason)")
            }

            var name = sockaddr_in()
            var nameLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let named = withUnsafeMutablePointer(to: &name) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    getsockname(fd, $0, &nameLen)
                }
            }
            guard named == 0 else {
                close(fd)
                throw CheckAssertionError(message: "mock server: getsockname failed")
            }
            self.port = UInt16(bigEndian: name.sin_port)
            self.listenerFD = fd
            serveQueue.async { [weak self] in self?.acceptLoop() }
        }

        var requests: [Request] {
            lock.lock(); defer { lock.unlock() }
            return recordedRequests
        }

        var connectionCount: Int {
            lock.lock(); defer { lock.unlock() }
            return recordedConnections
        }

        func stop() {
            lock.lock()
            stopped = true
            let fd = listenerFD
            listenerFD = -1
            lock.unlock()
            if fd >= 0 { close(fd) } // unblocks poll/accept immediately
            serveQueue.sync { }      // drain the accept loop
        }

        // Poll-driven accept loop: serial serving (one connection at a
        // time — the checks never need parallelism), stop-aware, with a
        // read deadline so a half-open client cannot wedge the suite.
        private func acceptLoop() {
            while true {
                var pfd = pollfd(fd: listenerFD, events: Int16(POLLIN), revents: 0)
                let ready = poll(&pfd, 1, 250)
                if ready <= 0 {
                    lock.lock(); let halt = stopped; lock.unlock()
                    if halt { return }
                    continue
                }
                var clientAddr = sockaddr()
                var clientLen = socklen_t(MemoryLayout<sockaddr>.size)
                let clientFD = accept(listenerFD, &clientAddr, &clientLen)
                guard clientFD >= 0 else {
                    lock.lock(); let halt = stopped; lock.unlock()
                    if halt { return }
                    continue
                }
                lock.lock(); recordedConnections += 1; lock.unlock()
                serve(clientFD)
            }
        }

        private func serve(_ fd: Int32) {
            defer { close(fd) }
            var deadline = timeval(tv_sec: 5, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &deadline, socklen_t(MemoryLayout<timeval>.size))

            // Headers: read until the blank line.
            var buffer = Data()
            var chunk = [UInt8](repeating: 0, count: 65536)
            let headerTerminator = Data("\r\n\r\n".utf8)
            while buffer.range(of: headerTerminator) == nil && buffer.count < 1_048_576 {
                let n = recv(fd, &chunk, chunk.count, 0)
                if n <= 0 { return }
                buffer.append(contentsOf: chunk[0..<n])
            }
            guard let headerEnd = buffer.range(of: headerTerminator) else { return }
            let headerBlock = String(data: buffer.subdata(in: 0..<headerEnd.lowerBound), encoding: .utf8) ?? ""
            let lines = headerBlock.components(separatedBy: "\r\n")
            guard let requestLine = lines.first else { return }
            let parts = requestLine.split(separator: " ")
            guard parts.count >= 2 else { return }
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                if let colon = line.firstIndex(of: ":") {
                    headers[String(line[..<colon]).lowercased()] =
                        line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                }
            }

            // Body: exactly Content-Length bytes more.
            var body = buffer.subdata(in: headerEnd.upperBound..<buffer.count)
            if let length = headers["content-length"].flatMap(Int.init) {
                while body.count < length {
                    let n = recv(fd, &chunk, chunk.count, 0)
                    if n <= 0 { return }
                    body.append(contentsOf: chunk[0..<n])
                }
            }

            let request = Request(method: String(parts[0]), path: String(parts[1]), headers: headers, body: body)
            lock.lock(); recordedRequests.append(request); lock.unlock()

            guard let response = handler(request) else {
                // Silence: hold the connection OPEN without answering —
                // the endpoint that will run out the caller's clock.
                // Sliced so stop() ends the hold promptly.
                for _ in 0..<100 {
                    lock.lock(); let halt = stopped; lock.unlock()
                    if halt { return }
                    Thread.sleep(forTimeInterval: 0.1)
                }
                return
            }
            var head = "HTTP/1.1 \(response.status)\r\n"
            for (name, value) in response.headers {
                head += "\(name): \(value)\r\n"
            }
            head += "Content-Length: \(response.body.count)\r\n"
            head += "Connection: close\r\n\r\n"
            var out = Data(head.utf8)
            out.append(response.body)
            var sent = 0
            out.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                while sent < out.count {
                    let n = send(fd, raw.baseAddress!.advanced(by: sent), out.count - sent, 0)
                    if n <= 0 { return }
                    sent += Int(n)
                }
            }
        }
    }

    /// One mock server + consent-granted defaults + a fresh audit
    /// directory, torn down afterwards — the standard fixture block.
    private func withMockServer(
        granted: Bool = true,
        handler: @escaping MockLoopbackServer.Handler,
        run body: (MockLoopbackServer, UserDefaults, URL) throws -> Void
    ) rethrows {
        guard let server = try? MockLoopbackServer(handler: handler) else {
            XCTFail("fixture setup: the mock loopback server must bind")
            return
        }
        defer { server.stop() }

        let suite = "endpoint-checks-\(UUID().uuidString)"
        UserDefaults().removePersistentDomain(forName: suite)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        if granted {
            ModelConsentStore.grant(defaults: defaults, at: endpointFixedInstant)
        }

        let auditDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("endpoint-audit-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: auditDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: auditDir) }

        try body(server, defaults, auditDir)
    }

    /// The default mock behavior: POST answers a standards-conformant
    /// chat completion, GET answers the model list — one server, both
    /// halves of the protocol.
    private var endpointDefaultHandler: MockLoopbackServer.Handler {
        { request in
            if request.method == "POST" { return .okJSON(self.endpointAssistantBody) }
            return .okJSON(self.endpointModelsBody)
        }
    }

    /// Bind a loopback port, note it, and stop listening — every
    /// connection to it is refused, the honest engine-down shape.
    private func closedLoopbackPort() throws -> UInt16 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw CheckAssertionError(message: "closed-port fixture: socket() failed")
        }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        var name = sockaddr_in()
        var nameLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &name) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &nameLen)
            }
        }
        close(fd)
        guard bound == 0, named == 0 else {
            throw CheckAssertionError(message: "closed-port fixture: bind/getsockname failed")
        }
        return UInt16(bigEndian: name.sin_port)
    }

    private func rawAuditEntryBytes(_ auditDir: URL) throws -> Data {
        try Data(contentsOf: auditDir.appendingPathComponent("entries.jsonl"))
    }

    // MARK: - AC1: the OpenAI-compatible chat client

    /// The chat call speaks the exact wire protocol: POST
    /// /v1/chat/completions, application/json, body exactly
    /// {model, messages, temperature} with the values sent.
    func testChatSendsTheOpenAIRequestShape() throws {
        try withMockServer(handler: endpointDefaultHandler) { server, defaults, auditDir in
            let client = makeEndpointClient(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let result = try syncAwait {
                await client.chat(model: self.endpointModelID,
                                  messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                                  temperature: 0.2)
            }
            guard case .success = result else {
                XCTFail("fixture: the chat call must succeed against the standards mock")
                return
            }
            let requests = server.requests
            XCTAssertEqual(requests.count, 1, "exactly one request reaches the wire")
            let wire = requests[0]
            XCTAssertEqual(wire.method, "POST")
            XCTAssertEqual(wire.path, "/v1/chat/completions")
            XCTAssertTrue(wire.headers["content-type"]?.hasPrefix("application/json") == true,
                          "the body declares its JSON content type")
            let body = try XCTUnwrap(try? JSONSerialization.jsonObject(with: wire.body) as? [String: Any],
                                     "the wire body must be a JSON object")
            XCTAssertEqual(Set(body.keys), ["model", "messages", "temperature"],
                           "exactly the OpenAI chat shape — nothing else rides along")
            XCTAssertEqual(body["model"] as? String, self.endpointModelID)
            XCTAssertEqual(body["temperature"] as? Double, 0.2)
            let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
            XCTAssertEqual(messages.count, 1)
            XCTAssertEqual(messages[0]["role"] as? String, "user")
            XCTAssertEqual(messages[0]["content"] as? String, self.endpointUserContent)
        }
    }

    /// A standards-conformant answer round-trips: the assistant's
    /// message content comes back with the response's measured byte
    /// count.
    func testChatRoundTripsAssistantContent() throws {
        try withMockServer(handler: endpointDefaultHandler) { server, defaults, auditDir in
            let client = makeEndpointClient(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let result = try syncAwait {
                await client.chat(model: self.endpointModelID,
                                  messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                                  temperature: 0.0)
            }
            guard case .success(let completion) = result else {
                XCTFail("the client must return the completion a conformant server sent")
                return
            }
            XCTAssertEqual(completion.content, endpointAssistantContent,
                           "choices[0].message.content arrives verbatim")
            XCTAssertEqual(completion.responseBytes, Data(self.endpointAssistantBody.utf8).count,
                           "the byte count is measured on the wire, not invented")
        }
    }

    // MARK: - AC2: loopback-only at the existing seam

    /// Every non-loopback endpoint — LAN, internet, DNS tricks,
    /// look-alike hosts, IPv6 forms — refuses BEFORE any socket exists,
    /// with the seam's own sentence verbatim, while a live mock server
    /// on this Mac records zero connections.
    func testNonLoopbackEndpointsRefusePreFlightAtTheSeam() throws {
        try withMockServer(handler: endpointDefaultHandler) { server, defaults, auditDir in
            let battery = [
                "http://10.0.0.5:8080/v1",
                "http://192.168.1.4:8080/v1",
                "http://172.16.3.2:8080/v1",
                "http://127.evil.com/v1",
                "http://localhost.attacker.com/v1",
                "http://127.0.0.1.nip.io/v1",
                "http://127.999.0.1/v1",
                "http://2130706433:8080/v1",
                "http://[2001:db8::1]:8080/v1",
                "http://[fe80::1]:8080/v1",
                "http://0:0:0:0:0:0:0:1:8080/v1",
            ]
            for raw in battery {
                let client = makeEndpointClient(endpoint: raw, defaults: defaults, auditDir: auditDir)
                let chat = try syncAwait {
                    await client.chat(model: self.endpointModelID,
                                      messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                                      temperature: 0.1)
                }
                guard case .failure(.refused(let sentence)) = chat else {
                    XCTFail("\(raw): a non-loopback endpoint must refuse pre-flight")
                    continue
                }
                guard case .failure(let seamSentence) = InferenceProvider.validatedEndpoint(raw) else {
                    XCTFail("\(raw): fixture must be seam-refused — the battery drifted")
                    continue
                }
                XCTAssertEqual(sentence, seamSentence,
                               "\(raw): the client forwards the seam's refusal verbatim — it never invents its own")
                let probe = try syncAwait { await client.probe() }
                guard case .failure(.refused) = probe else {
                    XCTFail("\(raw): the probe must refuse through the same seam")
                    continue
                }
            }
            XCTAssertEqual(server.connectionCount, 0,
                           "no non-loopback endpoint may open a socket — the seam is the only path")
            XCTAssertEqual(server.requests.count, 0)
        }
    }

    /// Redirects are never followed: a 3xx surfaces as its own honest
    /// non-2xx answer, exactly one request on the wire — and the
    /// client's session is pinned in source to carry no proxy and to
    /// answer nil to every redirect, so no network path around the
    /// validated loopback address exists.
    func testRedirectsAreNeverFollowedAndProxiesStayOff() throws {
        try withMockServer(handler: { _ in .redirect(to: "http://nonloopback.invalid/v1/models") }) { server, defaults, auditDir in
            let client = makeEndpointClient(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let result = try syncAwait { await client.probe() }
            guard case .failure(.httpStatus(let code, let sentence)) = result else {
                XCTFail("a redirect must surface as its own honest status, never be followed")
                return
            }
            XCTAssertEqual(code, 301)
            XCTAssertTrue(sentence.contains("301"), "the sentence names the status")
            XCTAssertTrue(sentence.contains("Redirects are never followed"),
                          "the sentence states the doctrine")
            XCTAssertEqual(server.requests.count, 1,
                           "the redirect is never followed — exactly one request on the wire")
        }
        let source = try endpointSource("Sources/SurgeonKit/EndpointClient.swift")
        XCTAssertTrue(source.contains("connectionProxyDictionary = [:]"),
                      "the session must carry no proxy — a system proxy would be a path around the seam")
        XCTAssertTrue(source.contains("willPerformHTTPRedirection"),
                      "the session must intercept redirects")
        XCTAssertTrue(source.contains("completionHandler(nil)"),
                      "redirects must be answered with nil — never followed")
    }

    // MARK: - AC3: the consent gate

    /// No consent → no socket, on both chat and probe, with the consent
    /// sentence; a grant lets the same call through; withdrawal blocks
    /// every future call again.
    func testConsentGatesEveryCallBeforeAnySocket() throws {
        try withMockServer(granted: false, handler: endpointDefaultHandler) { server, defaults, auditDir in
            let client = makeEndpointClient(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let chatCall = { try self.syncAwait {
                await client.chat(model: self.endpointModelID,
                                  messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                                  temperature: 0.1)
            } }
            let probeCall = { try self.syncAwait { await client.probe() } }

            guard case .failure(.refused(let chatSentence)) = try chatCall() else {
                XCTFail("without consent the chat call must refuse")
                return
            }
            XCTAssertEqual(chatSentence, ModelConsentStore.refusalSentence,
                           "the refusal is the consent sentence — one constant, pinned")
            guard case .failure(.refused(let probeSentence)) = try probeCall() else {
                XCTFail("without consent the probe must refuse too")
                return
            }
            XCTAssertEqual(probeSentence, ModelConsentStore.refusalSentence)
            XCTAssertEqual(server.connectionCount, 0,
                           "no consent — no socket. Nothing was composed, connected, or sent")

            // Grant: the same client, the same call — now it goes through.
            ModelConsentStore.grant(defaults: defaults, at: endpointFixedInstant)
            guard case .success = try chatCall() else {
                XCTFail("with consent recorded, the call must proceed")
                return
            }
            XCTAssertEqual(server.connectionCount, 1)

            // Withdraw: blocked again, immediately and totally.
            ModelConsentStore.withdraw(defaults: defaults)
            guard case .failure(.refused(let afterSentence)) = try chatCall() else {
                XCTFail("withdrawal must block every future call")
                return
            }
            XCTAssertEqual(afterSentence, ModelConsentStore.refusalSentence)
            guard case .failure(.refused) = try probeCall() else {
                XCTFail("withdrawal must block the probe too")
                return
            }
            XCTAssertEqual(server.connectionCount, 1,
                           "withdrawal stopped every future call — the count did not move")
        }
    }

    /// Consent persists: a grant written by one store instance reads
    /// back from a fresh instance over the same suite (the relaunch
    /// shape), at the exact pinned keys, and withdrawal is visible to
    /// every instance.
    func testConsentStatePersistsAcrossStoreInstances() throws {
        let suite = "endpoint-consent-\(UUID().uuidString)"
        UserDefaults().removePersistentDomain(forName: suite)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))

        XCTAssertFalse(ModelConsentStore.state(defaults: defaults).granted,
                       "a fresh install carries no consent — the default is refusal")

        ModelConsentStore.grant(defaults: defaults, at: endpointFixedInstant)
        XCTAssertEqual(defaults.bool(forKey: ConsentKeys.granted), true,
                       "the grant persists at the exact pinned key")
        let relaunched = try XCTUnwrap(UserDefaults(suiteName: suite))
        let state = ModelConsentStore.state(defaults: relaunched)
        XCTAssertTrue(state.granted, "a relaunch reads the grant back")
        XCTAssertEqual(state.grantedAt, endpointFixedInstant,
                       "the recorded instant round-trips verbatim")

        ModelConsentStore.withdraw(defaults: relaunched)
        XCTAssertFalse(ModelConsentStore.state(defaults: defaults).granted,
                       "withdrawal is total — no instance sees consent afterwards")
        XCTAssertNil(ModelConsentStore.state(defaults: defaults).grantedAt)
    }

    // MARK: - AC4: content-free audit, byte-level

    /// Every call commits a content-free `modelCall` entry: the audit
    /// FILE's raw bytes carry endpoint host:port, model id, and the
    /// request/response byte counts measured on the wire, plus outcome
    /// — and provably never carry the message content, checked against
    /// the file's bytes themselves.
    func testEveryCallCommitsAContentFreeAuditEntry() throws {
        try withMockServer(handler: endpointDefaultHandler) { server, defaults, auditDir in
            let client = makeEndpointClient(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let chat = try syncAwait {
                await client.chat(model: self.endpointModelID,
                                  messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                                  temperature: 0.0)
            }
            guard case .success = chat else {
                XCTFail("fixture: the chat call must succeed")
                return
            }
            let probe = try syncAwait { await client.probe() }
            guard case .success = probe else {
                XCTFail("fixture: the probe must succeed")
                return
            }

            // The stored chain reloads verified, all modelCall, at the
            // caller-supplied instants.
            let store = AuditLogStore(directory: auditDir)
            guard case .success(let loaded) = store.load(),
                  case .verified(let count, _) = loaded.condition else {
                XCTFail("the audit entries must persist as a verified chain")
                return
            }
            XCTAssertEqual(count, 2, "one entry per attempt: chat, then probe")
            XCTAssertEqual(loaded.log.entries.map(\.kind), [.modelCall, .modelCall])
            XCTAssertTrue(loaded.log.entries.allSatisfy { $0.timestamp == endpointFixedInstant },
                          "instants are caller-supplied data — deterministic")

            // Byte-level, against the FILE itself: labels and counts in.
            let raw = try rawAuditEntryBytes(auditDir)
            let text = String(decoding: raw, as: UTF8.self)
            let hostPort = "127.0.0.1:\(server.port)"
            let expectedRequest = try JSONEncoder().encode(
                EndpointWireBody(model: self.endpointModelID,
                                 messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                                 temperature: 0.0)).count
            XCTAssertTrue(text.contains("endpoint=\(hostPort)"), "the entry names the endpoint host:port")
            XCTAssertTrue(text.contains("model=\(self.endpointModelID)"), "the entry names the model id")
            XCTAssertTrue(text.contains("requestBytes=\(expectedRequest)"),
                          "the request byte count is what the wire actually carried")
            XCTAssertTrue(text.contains("responseBytes=\(Data(self.endpointAssistantBody.utf8).count)"),
                          "the response byte count is what the wire actually carried")
            XCTAssertTrue(text.contains("outcome=ok"), "the outcome is a label")
            XCTAssertTrue(text.contains("model=probe"),
                           "the probe entry carries the probe label — it names no model by design")

            // And the message content is provably absent from the bytes.
            XCTAssertNil(raw.range(of: Data(self.endpointUserContent.utf8)),
                         "the request content must never cross into the audit trail")
            XCTAssertNil(raw.range(of: Data(endpointAssistantContent.utf8)),
                         "the response content must never cross into the audit trail")
            XCTAssertNil(raw.range(of: Data("teaching file".utf8)),
                         "no fragment of the message content rides along")
        }
    }

    /// A failed call still audits its outcome: a closed port (the
    /// engine-down shape) leaves a connection-refused entry with the
    /// composed request bytes and zero response bytes.
    func testFailedCallsStillAuditTheirOutcome() throws {
        let port = try closedLoopbackPort()
        let suite = "endpoint-failed-\(UUID().uuidString)"
        UserDefaults().removePersistentDomain(forName: suite)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        ModelConsentStore.grant(defaults: defaults, at: endpointFixedInstant)

        let auditDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("endpoint-audit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: auditDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: auditDir) }

        let client = makeEndpointClient(
            endpoint: "http://127.0.0.1:\(port)/v1",
            defaults: defaults, auditDir: auditDir)
        let result = try syncAwait {
            await client.chat(model: self.endpointModelID,
                              messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                              temperature: 0.0)
        }
        guard case .failure(.connectionRefused) = result else {
            XCTFail("a closed port is a connection refusal — the honest engine-down answer")
            return
        }

        let raw = try rawAuditEntryBytes(auditDir)
        let text = String(decoding: raw, as: UTF8.self)
        let expectedRequest = try JSONEncoder().encode(
            EndpointWireBody(model: self.endpointModelID,
                             messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                             temperature: 0.0)).count
        XCTAssertTrue(text.contains("outcome=connection-refused"),
                      "the failure is recorded with its own outcome label")
        XCTAssertTrue(text.contains("responseBytes=0"), "nothing came back — zero response bytes")
        XCTAssertTrue(text.contains("requestBytes=\(expectedRequest)"),
                      "the composed request bytes are counted even though nothing was sent")
    }

    // MARK: - Honest errors

    /// Connection refused, non-200, and malformed body each surface a
    /// DISTINCT sentence; the non-200 sentence names its code.
    func testErrorSentencesAreDistinctAndHonest() throws {
        // Connection refused: a closed port on this Mac.
        let port = try closedLoopbackPort()
        let refusedSentence: String
        do {
            let suite = "endpoint-errors-1-\(UUID().uuidString)"
            UserDefaults().removePersistentDomain(forName: suite)
            defer { UserDefaults().removePersistentDomain(forName: suite) }
            let defaults = UserDefaults(suiteName: suite)!
            ModelConsentStore.grant(defaults: defaults, at: endpointFixedInstant)
            let auditDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("endpoint-audit-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: auditDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: auditDir) }
            let client = makeEndpointClient(
                endpoint: "http://127.0.0.1:\(port)/v1",
                defaults: defaults, auditDir: auditDir)
            let result = try syncAwait {
                await client.chat(model: self.endpointModelID,
                                  messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                                  temperature: 0.0)
            }
            guard case .failure(.connectionRefused(let sentence)) = result else {
                XCTFail("the closed port must surface as connection refused")
                return
            }
            refusedSentence = sentence
        }
        XCTAssertTrue(refusedSentence.contains("127.0.0.1:\(port)"),
                      "the refusal names the address that did not answer")

        // Non-200: the mock answers 500.
        var statusSentence = ""
        try withMockServer(handler: { _ in .internalError() }) { server, defaults, auditDir in
            let client = makeEndpointClient(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let result = try syncAwait {
                await client.chat(model: self.endpointModelID,
                                  messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                                  temperature: 0.0)
            }
            guard case .failure(.httpStatus(let code, let sentence)) = result else {
                XCTFail("a 500 must surface as its status")
                return
            }
            XCTAssertEqual(code, 500)
            statusSentence = sentence
        }
        XCTAssertTrue(statusSentence.contains("500"), "the sentence names the code")

        // Malformed: 200 with a body that is not a completion.
        var malformedSentence = ""
        try withMockServer(handler: { _ in .garbage() }) { server, defaults, auditDir in
            let client = makeEndpointClient(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let result = try syncAwait {
                await client.chat(model: self.endpointModelID,
                                  messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                                  temperature: 0.0)
            }
            guard case .failure(.malformedBody(let sentence)) = result else {
                XCTFail("a 200 with garbage must surface as malformed, never be guessed around")
                return
            }
            malformedSentence = sentence
        }
        XCTAssertTrue(malformedSentence.contains("not an OpenAI chat completion"))

        // Distinct sentences — each failure says its own thing.
        XCTAssertNotEqual(refusedSentence, statusSentence)
        XCTAssertNotEqual(statusSentence, malformedSentence)
        XCTAssertNotEqual(refusedSentence, malformedSentence)
    }

    /// A silent endpoint runs out the client's clock and says so, with
    /// its own sentence — not a generic transport error.
    func testTimeoutSurfacesItsOwnSentence() throws {
        try withMockServer(handler: { _ in nil }) { server, defaults, auditDir in
            let client = makeEndpointClient(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir,
                configuration: EndpointClient.Configuration(chatTimeout: 1, probeTimeout: 1))
            let started = Date()
            let result = try syncAwait {
                await client.chat(model: self.endpointModelID,
                                  messages: [ChatMessage(role: "user", content: self.endpointUserContent)],
                                  temperature: 0.0)
            }
            let elapsed = Date().timeIntervalSince(started)
            guard case .failure(.timedOut(let sentence)) = result else {
                XCTFail("a silent endpoint must run out the clock, not hang forever")
                return
            }
            XCTAssertTrue(sentence.contains("1 second"),
                          "the sentence states the bound that ran out")
            XCTAssertLessThan(elapsed, 10,
                              "the timeout fires near its configured bound, not the system default")
            XCTAssertEqual(server.requests.count, 1,
                           "the request reached the wire and was recorded before the silence")
        }
    }

    // MARK: - AC5: the pane drives the real client

    /// Source pins: the pane's Test Connection goes through the
    /// SurgeonKit client (the app layer performs no networking of its
    /// own), the consent decision is offered in the pane, and the new
    /// chrome keys exist in both languages.
    func testPaneProbeDrivesTheRealClientAndConsentIsOffered() throws {
        let pane = try endpointSource("Sources/KestrelSurgicalApp/ProviderPaneView.swift")
        XCTAssertTrue(pane.contains("EndpointClient("),
                      "Test Connection must drive the real SurgeonKit client")
        XCTAssertFalse(pane.contains("URLSession"),
                       "the app layer performs no networking of its own — the client owns transport")
        XCTAssertTrue(pane.contains("ModelConsentStore.grant"),
                      "the pane offers the consent grant")
        XCTAssertTrue(pane.contains("ModelConsentStore.withdraw"),
                      "the pane offers consent withdrawal")
        let consentKeys: [AppChromeKey] = [
            .settingsConsentTitle, .settingsConsentCaption,
            .settingsConsentGranted, .settingsConsentAbsent,
            .settingsConsentGrant, .settingsConsentGrantHelp,
            .settingsConsentWithdraw, .settingsConsentWithdrawHelp,
        ]
        for key in consentKeys {
            XCTAssertFalse(AppChrome.string(key, language: .en).isEmpty,
                           "\(key): EN must carry the string")
            XCTAssertFalse(AppChrome.string(key, language: .es).isEmpty,
                           "\(key): ES must carry the string")
        }
    }

    // MARK: - AC6: the 2.1 model seam — one conformor, never the client

    /// The endpoint client is transport only — it conforms to nothing
    /// on the 2.1 model seam. Since mission 2.3 the seam carries its
    /// one requirement and exactly ONE conformor exists:
    /// `EndpointModelAssist`, a separate adapter that routes every
    /// call THROUGH this client (consent, seam, audit stay the
    /// client's; pinned by AgentOutputChecks and the pipeline suite's
    /// seam check). The client itself stays seam-clean.
    func testClientGainsNoModelSeamConformor() throws {
        let client = try endpointSource("Sources/SurgeonKit/EndpointClient.swift")
        XCTAssertFalse(client.contains("ModelAssistProvider"),
                       "the endpoint client must not conform to the model seam — the one conformor is the EndpointModelAssist adapter that routes through it")
        let pipeline = try endpointSource("Sources/SurgeonKit/AgentPipeline.swift")
        XCTAssertTrue(pipeline.contains("public protocol ModelAssistProvider: Sendable {"),
                      "the seam stays declared in the pipeline file, now carrying mission 2.3's assist requirement")
        XCTAssertTrue(pipeline.contains("func assist(_ request: ModelAssistRequest) async -> Result<ModelAssistAnswer, EndpointCallError>"),
                      "the seam's one requirement is the assist call — typed input, typed answer, the client's honest errors")
    }

    static let __endpointClientCheckSet = CheckSet(
        suite: "EndpointClientChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testChatSendsTheOpenAIRequestShape") { try $0.testChatSendsTheOpenAIRequestShape() },
            .init(name: "testChatRoundTripsAssistantContent") { try $0.testChatRoundTripsAssistantContent() },
            .init(name: "testNonLoopbackEndpointsRefusePreFlightAtTheSeam") { try $0.testNonLoopbackEndpointsRefusePreFlightAtTheSeam() },
            .init(name: "testRedirectsAreNeverFollowedAndProxiesStayOff") { try $0.testRedirectsAreNeverFollowedAndProxiesStayOff() },
            .init(name: "testConsentGatesEveryCallBeforeAnySocket") { try $0.testConsentGatesEveryCallBeforeAnySocket() },
            .init(name: "testConsentStatePersistsAcrossStoreInstances") { try $0.testConsentStatePersistsAcrossStoreInstances() },
            .init(name: "testEveryCallCommitsAContentFreeAuditEntry") { try $0.testEveryCallCommitsAContentFreeAuditEntry() },
            .init(name: "testFailedCallsStillAuditTheirOutcome") { try $0.testFailedCallsStillAuditTheirOutcome() },
            .init(name: "testErrorSentencesAreDistinctAndHonest") { try $0.testErrorSentencesAreDistinctAndHonest() },
            .init(name: "testTimeoutSurfacesItsOwnSentence") { try $0.testTimeoutSurfacesItsOwnSentence() },
            .init(name: "testPaneProbeDrivesTheRealClientAndConsentIsOffered") { try $0.testPaneProbeDrivesTheRealClientAndConsentIsOffered() },
            .init(name: "testClientGainsNoModelSeamConformor") { try $0.testClientGainsNoModelSeamConformor() },
        ])
}
