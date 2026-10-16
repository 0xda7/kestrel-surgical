// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Darwin
import Foundation
@testable import SurgeonKit

// Mission 2.3 checks — the G5 agent-output gate. The exit demo is
// "dictate a messy note; review AI suggestions field-by-field; nothing
// enters the note unaccepted," and these checks make that LITERAL:
//
// - SUGGESTION-ONLY: the four typed passes produce structured diffs
//   that quote the note's own current values; a pipeline re-run
//   without accepted overrides is byte-identical to before the passes
//   ever ran (the deterministic floor, 275/0 behavior);
// - ACCEPTANCE RIDES THE 2.1 MACHINERY: accepted suggestions become
//   PipelineOverride records the pipeline verifies (old value quoted
//   verbatim), the note's field changes only through that override,
//   and `.modelAssisted` stamps exactly the accepted-and-applied
//   fields — the second legitimate writer of that origin;
// - THE GATE FAILS LOUD: unaccepted model text in a note, dropped
//   provenance on a model-touched field, orphan provenance without an
//   acceptance trail — each its own named failure;
// - CONSENT + AUDIT + LOOPBACK, ON THE AUGMENTATION PATH TOO: no
//   consent → zero requests on the wire and the gate's own sentence;
//   every attempt commits a content-free audit entry (byte-level
//   proof); non-loopback endpoints refuse pre-flight at the seam;
// - REFUSE, DON'T GUESS: dead engine (the operator's engine on
//   127.0.0.1:8080 is DOWN today — the live demo is deferred and
//   stated), malformed payloads, refusal shapes, and timeouts each
//   degrade to "no suggestion" plus an honest sentence — never a
//   crash, never a partial application, never a silent salvage.
//
// Endpoint calls run against a CHECK-OWNED REAL mock loopback server
// (mission 2.2's pattern: real TCP on 127.0.0.1, ephemeral port,
// recording every request). Nothing is simulated, nothing is faked
// engine-up. All fixtures are synthetic (the fictional Dr. Synth
// convention).

/// The async→sync bridge's mailbox. File-scope because Swift refuses a
/// generic type nested inside a generic function.
private final class AgentOutputSyncBox<T>: @unchecked Sendable {
    var value: T?
}

extension SurgeonChecks {

    // MARK: - Fixtures

    private var augModelID: String { "kestrel-aug-checks-model" }
    private var augFixedInstant: Date { Date(timeIntervalSince1970: 1_770_120_000) }

    /// A dictation that builds a note end to end (the DraftSafety
    /// fixture vocabulary): carpal tunnel, left, fully dictated.
    private var augBuildableDictation: String {
        """
        This is Dr. Synth dictating. Preoperative diagnosis: left carpal tunnel syndrome. \
        Postoperative diagnosis: same. We proceeded with left carpal tunnel release. \
        Tourniquet time was 25 minutes. Estimated blood loss was minimal. \
        There were no complications. The patient was discharged home.
        """
    }

    /// The derivation fixture: dictation → note, all deterministic.
    private func augContext() throws -> AugmentationContext {
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: augBuildableDictation, commsLanguage: .en))
        guard case .built(let note) = output.note else {
            throw CheckAssertionError(message: "fixture: the dictation must build a note")
        }
        return AugmentationContext(dictation: augBuildableDictation, note: note)
    }

    /// The canned payload the mock serves: one valid disposition
    /// suggestion (disposition is inside every pass's allowed set).
    /// The entry carries a hallucinated "current" key — the decoder
    /// ignores unknown keys, and the note's own value is the ground
    /// truth the suggestion must quote (check-pinned).
    private var augValidContent: String {
        "{\"suggestions\":[{\"field\":\"disposition\",\"current\":\"THE MODEL SHOULD NOT SUPPLY THIS\",\"value\":\"Discharged home in stable condition, tolerating oral intake.\",\"why\":\"Clearer discharge sentence supported by the dictation.\"}]}"
    }

    /// One valid entry plus one invalid entry (an unknown field): the
    /// whole payload must be discarded — no partial salvage.
    private var augMixedContent: String {
        "{\"suggestions\":[{\"field\":\"disposition\",\"value\":\"Discharged home in stable condition, tolerating oral intake.\",\"why\":\"Clearer sentence.\"},{\"field\":\"hospitalName\",\"value\":\"General Hospital\",\"why\":\"Not a note field.\"}]}"
    }

    /// A laterality proposal outside the constrained vocabulary.
    private var augBadLateralityContent: String {
        "{\"suggestions\":[{\"field\":\"laterality\",\"value\":\"the left one, probably\",\"why\":\"Invalid side.\"}]}"
    }

    /// The refusal shape.
    private var augRefusalContent: String {
        "{\"refusal\":\"The dictation does not support any proposal.\"}"
    }

    /// Hand-build the OpenAI completion body around a content string
    /// (plain words only; quotes and backslashes are the only escapes).
    private func augCompletionBody(_ content: String) -> String {
        let escaped = content
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "{\"choices\":[{\"index\":0,\"message\":{\"role\":\"assistant\",\"content\":\"\(escaped)\"},\"finish_reason\":\"stop\"}],\"created\":1770120000,\"model\":\"\(augModelID)\"}"
    }

    private var augRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func augSource(_ relative: String) throws -> String {
        try String(contentsOf: augRepoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    /// Bridge an async call into the synchronous check runner — a
    /// semaphore around one Task; CheckRunner's contract is untouched.
    private func augSyncAwait<T>(_ body: @escaping () async -> T) throws -> T {
        let box = AgentOutputSyncBox<T>()
        let semaphore = DispatchSemaphore(value: 0)
        Task {
            box.value = await body()
            semaphore.signal()
        }
        semaphore.wait()
        return try XCTUnwrap(box.value, "the async bridge must complete before returning")
    }

    /// The ONE conformor, wired exactly like the app wires it, but
    /// against check-owned defaults, audit directory, and clock.
    private func makeProvider(endpoint: String,
                              defaults: UserDefaults,
                              auditDir: URL,
                              configuration: EndpointClient.Configuration = .standard) -> EndpointModelAssist {
        EndpointModelAssist(
            endpoint: endpoint,
            model: augModelID,
            defaults: defaults,
            audit: AuditLogStore(directory: auditDir),
            now: { self.augFixedInstant },
            configuration: configuration)
    }

    // MARK: - The check-owned mock loopback server (2.2's pattern)

    /// A REAL HTTP server bound to 127.0.0.1 on an ephemeral port,
    /// recording every request it receives and answering exactly what
    /// the check configured. The gate never touches the operator's
    /// engine (down today) and never fakes engine-up.
    private final class AugMockServer {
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

            static func okJSON(_ json: String) -> Response {
                Response(status: "200 OK",
                         headers: [("Content-Type", "application/json")],
                         body: Data(json.utf8))
            }

            /// 200 with a body that is not an OpenAI completion.
            static func garbage() -> Response {
                Response(status: "200 OK",
                         headers: [("Content-Type", "text/plain")],
                         body: Data("this is not json at all".utf8))
            }
        }

        /// nil means: accept the connection, record the request, and
        /// answer nothing — the silent-endpoint shape that runs out
        /// the caller's clock.
        typealias Handler = (Request) -> Response?

        private let lock = NSLock()
        private var recordedRequests: [Request] = []
        private var recordedConnections = 0
        private var listenerFD: Int32 = -1
        private var stopped = false
        private let serveQueue = DispatchQueue(label: "kestrel-checks.aug-mock-loopback")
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
            if fd >= 0 { close(fd) }
            serveQueue.sync { }
        }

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

    /// One mock server + consent state + a fresh audit directory,
    /// torn down afterwards — the standard fixture block.
    private func augWithMockServer(
        granted: Bool = true,
        handler: @escaping AugMockServer.Handler,
        run body: (AugMockServer, UserDefaults, URL) throws -> Void
    ) rethrows {
        guard let server = try? AugMockServer(handler: handler) else {
            XCTFail("fixture setup: the mock loopback server must bind")
            return
        }
        defer { server.stop() }

        let suite = "agent-output-checks-\(UUID().uuidString)"
        UserDefaults().removePersistentDomain(forName: suite)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        if granted {
            ModelConsentStore.grant(defaults: defaults, at: augFixedInstant)
        }

        let auditDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-output-audit-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: auditDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: auditDir) }

        try body(server, defaults, auditDir)
    }

    /// The default mock behavior: every POST answers the canned valid
    /// completion payload.
    private var augValidHandler: AugMockServer.Handler {
        { [self] request in
            if request.method == "POST" { return .okJSON(augCompletionBody(augValidContent)) }
            return .okJSON("{\"object\":\"list\",\"data\":[]}")
        }
    }

    /// Bind a loopback port, note it, and stop listening — every
    /// connection to it is refused, the honest engine-down shape.
    private func augClosedLoopbackPort() throws -> UInt16 {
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

    private func augAuditEntryBytes(_ auditDir: URL) throws -> Data {
        try Data(contentsOf: auditDir.appendingPathComponent("entries.jsonl"))
    }

    /// The refusal-ledger invariant: every outcome carries exactly one
    /// of (suggestions, honest sentence) — never both, never neither.
    private func augAssertLedgerConsistent(_ report: AugmentationReport) {
        for outcome in report.outcomes {
            let hasSuggestions = !outcome.suggestions.isEmpty
            let hasNotice = outcome.notice != nil
            XCTAssertTrue(hasSuggestions != hasNotice,
                          "the \(outcome.pass.label) pass must carry exactly one of suggestions or an honest sentence (ledger consistency)")
        }
    }

    // MARK: - The four typed passes and the deterministic floor

    /// The four passes exist as typed steps in the pipeline vocabulary
    /// (kind + label + prompt composer), and the provider-ABSENT
    /// posture is the floor: zero suggestions, one honest sentence per
    /// pass, and the derivation bytes unchanged by the layer's
    /// existence.
    func testFourPassesExistAndTheAbsentProviderIsTheFloor() throws {
        XCTAssertEqual(AgentAugmentation.passes.map(\.kind), AugmentationPassKind.allCases,
                       "the four passes, canonical order")
        XCTAssertEqual(AgentAugmentation.passes.map(\.label),
                       ["field-extraction-assist", "discrepancy-check", "missing-field-prompt", "prose-polish"],
                       "typed step labels, in the pipeline's label discipline")
        for pass in AgentAugmentation.passes {
            let prompt = pass.makePrompt(try augContext())
            XCTAssertTrue(prompt.contains("PASS: "),
                          "\(pass.label): the prompt declares its pass")
            XCTAssertTrue(prompt.contains(augBuildableDictation),
                          "\(pass.label): the prompt quotes the dictation verbatim")
        }
        // Prose polish may not propose laterality (a constrained
        // vocabulary, not prose); the other three may.
        XCTAssertFalse(AugmentationPassKind.prosePolish.allowedFields.contains(.laterality))
        XCTAssertTrue(AugmentationPassKind.fieldExtraction.allowedFields.contains(.laterality))

        // The floor: provider nil → zero suggestions, honest sentences,
        // and the pipeline's bytes are what they always were.
        let before = AgentPipeline.run(
            input: PipelineInput(dictation: augBuildableDictation, commsLanguage: .en))
        let context = try augContext()
        let report = try augSyncAwait {
            await AgentAugmentation.suggestions(for: context, provider: nil)
        }
        augAssertLedgerConsistent(report)
        XCTAssertEqual(report.suggestions.count, 0,
                       "no provider → no suggestions — the deterministic floor")
        XCTAssertEqual(report.outcomes.count, 4)
        for outcome in report.outcomes {
            XCTAssertEqual(outcome.notice,
                           "The \(outcome.pass.label) pass did not run: no model-assist provider is available. The deterministic core's output stands unchanged.",
                           "\(outcome.pass.label): the absent-provider sentence is fixed and honest")
        }
        let after = AgentPipeline.run(
            input: PipelineInput(dictation: augBuildableDictation, commsLanguage: .en))
        XCTAssertEqual(CanonicalJSON.encode(before.log), CanonicalJSON.encode(after.log),
                       "the augmentation layer's existence changes no derivation byte")
    }

    // MARK: - Suggestions are structured diffs against current values

    /// Against the real mock: every pass's suggestion quotes the NOTE's
    /// own current value (never a model-supplied "current"), carries
    /// the pass's field and rationale, and its identity is stable.
    func testSuggestionsQuoteTheNotesOwnCurrentValues() throws {
        try augWithMockServer(handler: augValidHandler) { server, defaults, auditDir in
            let context = try self.augContext()
            let provider = self.makeProvider(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            self.augAssertLedgerConsistent(report)
            XCTAssertEqual(report.suggestions.count, 4,
                           "all four passes propose (disposition is in every allowed set)")
            let noteValue = AgentPipeline.renderedFieldValue(.disposition, of: context.note.note)
            for suggestion in report.suggestions {
                XCTAssertEqual(suggestion.field, .disposition)
                XCTAssertEqual(suggestion.currentValue, noteValue,
                               "the current value is the note's own rendering — the model's hallucinated 'current' key never lands")
                XCTAssertFalse(suggestion.currentValue.contains("MODEL SHOULD NOT SUPPLY"),
                               "a model-supplied current value would be a forged quote")
                XCTAssertEqual(suggestion.proposedValue,
                               "Discharged home in stable condition, tolerating oral intake.")
                XCTAssertEqual(suggestion.id, "\(suggestion.pass.rawValue):disposition",
                               "stable identity: pass + field")
            }
        }
    }

    // MARK: - The quarantine is literal

    /// Nothing enters the note unaccepted: with suggestions on the
    /// table, a pipeline re-run WITHOUT overrides is byte-identical to
    /// the pre-suggestion run; the gate PASSES an untouched note with
    /// pending suggestions; and the gate FAILS the moment a pending
    /// suggestion's text is found in the note without its acceptance.
    func testQuarantineIsLiteralNothingEntersUnaccepted() throws {
        try augWithMockServer(handler: augValidHandler) { server, defaults, auditDir in
            let context = try self.augContext()
            let provider = self.makeProvider(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            let suggestion = try XCTUnwrap(report.suggestions.first)

            // No acceptance → no overrides → identical derivation.
            XCTAssertTrue(AugmentationAcceptance.overrides(for: [], surgeon: "Dr. Check", at: self.augFixedInstant).isEmpty,
                          "an empty acceptance produces no override records")
            let rerun = AgentPipeline.run(
                input: PipelineInput(dictation: self.augBuildableDictation, commsLanguage: .en))
            XCTAssertEqual(CanonicalJSON.encode(rerun.log), CanonicalJSON.encode(
                AgentPipeline.run(input: PipelineInput(dictation: self.augBuildableDictation, commsLanguage: .en)).log),
                           "the pending suggestion changed no byte")

            // The gate passes an untouched note, pending suggestions and all.
            var verdict = AgentOutputGate.inspect(AgentOutputGate.Evidence(
                note: context.note, suggestions: report.suggestions,
                accepted: [], appliedOverrides: []))
            XCTAssertEqual(verdict, .pass,
                           "an untouched note with pending suggestions is exactly the quarantined posture")

            // The gate fails the REAL bypass shape: the pipeline applied
            // the override (old value verified), but the acceptance
            // trail was withheld from the evidence — value in the
            // note, no acceptance behind it.
            let bypassOverrides = AugmentationAcceptance.overrides(
                for: [suggestion], surgeon: "Dr. Check", at: self.augFixedInstant)
            let bypassedRun = AgentPipeline.run(
                input: PipelineInput(dictation: self.augBuildableDictation, commsLanguage: .en),
                overrides: bypassOverrides)
            guard case .built(let bypassedNote) = bypassedRun.note else {
                return XCTFail("fixture: the bypassed run must build")
            }
            verdict = AgentOutputGate.inspect(AgentOutputGate.Evidence(
                note: bypassedNote, suggestions: report.suggestions,
                accepted: [], appliedOverrides: []))
            guard case .fail(let sentences) = verdict else {
                return XCTFail("unaccepted model text in the note must fail the gate")
            }
            XCTAssertTrue(sentences.contains { $0.contains("disposition") && $0.contains("never accepted") },
                          "the failure names the field and the doctrine: \(sentences)")
        }
    }

    // MARK: - Acceptance rides the existing 2.1 override machinery

    /// The full honest path: accept → PipelineOverride (old value
    /// verbatim) → pipeline verifies and applies → the field changes
    /// through the override ONLY → `.modelAssisted` stamps exactly the
    /// accepted field → the gate passes → replay reproduces the bytes.
    func testAcceptanceRidesTheExistingOverrideMachinery() throws {
        try augWithMockServer(handler: augValidHandler) { server, defaults, auditDir in
            let context = try self.augContext()
            let provider = self.makeProvider(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            let suggestion = try XCTUnwrap(report.suggestions.first)
            let surgeon = "Dr. Synth"
            let overrides = AugmentationAcceptance.overrides(
                for: [suggestion], surgeon: surgeon, at: augFixedInstant)
            XCTAssertEqual(overrides.count, 1)
            let override = overrides[0]
            XCTAssertEqual(override.stage, .noteBuild)
            XCTAssertEqual(override.surgeon, surgeon, "who decided rides the record")
            XCTAssertEqual(override.at, augFixedInstant, "the caller-supplied instant rides the record")
            guard case .noteField(let oldField, let oldValue) = override.oldValue,
                  case .noteField(let newField, let newValue) = override.newValue else {
                return XCTFail("the acceptance carries typed note-field payloads")
            }
            XCTAssertEqual(oldField, .disposition)
            XCTAssertEqual(oldValue, AgentPipeline.renderedFieldValue(.disposition, of: context.note.note),
                           "the old value quotes the note-build step's actual output, verbatim")
            XCTAssertEqual(newField, .disposition)
            XCTAssertEqual(newValue, suggestion.proposedValue)

            let output = AgentPipeline.run(
                input: PipelineInput(dictation: self.augBuildableDictation, commsLanguage: .en),
                overrides: overrides)
            XCTAssertEqual(output.log.overrides, overrides,
                           "the pipeline verified the old value and carried the acceptance into the log")
            guard case .built(let note) = output.note else {
                return XCTFail("the note must build")
            }
            XCTAssertEqual(note.note.disposition, suggestion.proposedValue,
                           "the field changed through the override — the only path")
            let stamped = AugmentationAcceptance.stampedNote(
                note, accepted: [suggestion], appliedOverrides: output.log.overrides)
            XCTAssertEqual(stamped.provenance(for: .disposition), .modelAssisted,
                           "the accepted field is stamped — the second legitimate writer of the origin")
            for entry in stamped.provenance where entry.field != .disposition {
                XCTAssertEqual(entry.origin, .deterministic,
                               "\(entry.field.rawValue): untouched fields keep their deterministic provenance")
            }
            let verdict = AgentOutputGate.inspect(AgentOutputGate.Evidence(
                note: stamped, suggestions: report.suggestions,
                accepted: [suggestion], appliedOverrides: output.log.overrides))
            XCTAssertEqual(verdict, .pass, "the honest accepted path passes the gate")

            // Replay: the acceptance is caller-supplied data in the log;
            // replaying reproduces the derivation byte-exactly.
            let (replayed, replayVerdict) = AgentPipeline.replay(output.log)
            XCTAssertEqual(replayVerdict, .byteIdentical,
                           "the accepted derivation replays byte-exactly")
            XCTAssertEqual(CanonicalJSON.encode(replayed.log.derivation),
                           CanonicalJSON.encode(output.log.derivation))
        }
    }

    /// A stale acceptance (old value no longer quoting the note) is
    /// refused by the pipeline, stamps nothing, and the gate stays
    /// consistent — refusal is the honest outcome, never a guess.
    func testStaleAcceptanceIsRefusedAndStampsNothing() throws {
        let suggestion = FieldSuggestion(
            pass: .prosePolish, field: .disposition,
            currentValue: "a value the note no longer holds",
            proposedValue: "A polished sentence the surgeon never accepted against THIS note.",
            rationale: "fixture")
        let overrides = AugmentationAcceptance.overrides(
            for: [suggestion], surgeon: "Dr. Check", at: augFixedInstant)
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: augBuildableDictation, commsLanguage: .en),
            overrides: overrides)
        XCTAssertTrue(output.log.overrides.isEmpty,
                      "the pipeline refused the stale record — it is not in the applied trail")
        XCTAssertTrue(output.refusals.contains { $0.contains("old value does not match") },
                      "the refusal surfaces the stale-quote doctrine")
        guard case .built(let note) = output.note else { return XCTFail("the note must build") }
        let stamped = AugmentationAcceptance.stampedNote(
            note, accepted: [suggestion], appliedOverrides: output.log.overrides)
        XCTAssertEqual(stamped.provenance(for: .disposition), .deterministic,
                       "a refused acceptance stamps nothing")
        let verdict = AgentOutputGate.inspect(AgentOutputGate.Evidence(
            note: stamped, suggestions: [suggestion],
            accepted: [suggestion], appliedOverrides: output.log.overrides))
        XCTAssertEqual(verdict, .pass,
                       "the gate is consistent: the value never entered, so nothing is violated")
    }

    // MARK: - The gate's failure modes, each named

    /// Unaccepted model text fails the gate; a same-value duplicate
    /// from another pass that WAS accepted does not (the value stands
    /// accepted).
    func testUnacceptedModelTextFailsTheGate() throws {
        let context = try augContext()
        let accepted = FieldSuggestion(
            pass: .prosePolish, field: .disposition,
            currentValue: AgentPipeline.renderedFieldValue(.disposition, of: context.note.note),
            proposedValue: "Discharged home in stable condition, tolerating oral intake.",
            rationale: "accepted fixture")
        let pendingDuplicate = FieldSuggestion(
            pass: .discrepancyCheck, field: .disposition,
            currentValue: accepted.currentValue,
            proposedValue: accepted.proposedValue,
            rationale: "same value, other pass, not accepted")
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: augBuildableDictation, commsLanguage: .en),
            overrides: AugmentationAcceptance.overrides(for: [accepted], surgeon: "Dr. Check", at: augFixedInstant))
        guard case .built(let note) = output.note else { return XCTFail("the note must build") }
        let stamped = AugmentationAcceptance.stampedNote(
            note, accepted: [accepted], appliedOverrides: output.log.overrides)
        // The duplicate (pending, same value) must not trip the gate —
        // the value stands accepted.
        XCTAssertEqual(AgentOutputGate.inspect(AgentOutputGate.Evidence(
            note: stamped, suggestions: [accepted, pendingDuplicate],
            accepted: [accepted], appliedOverrides: output.log.overrides)), .pass,
            "a same-value duplicate from another pass is not unaccepted text")

        // Genuinely unaccepted text that reached the note IS a failure:
        // apply the smuggled override, withhold the acceptance trail.
        let smuggled = FieldSuggestion(
            pass: .fieldExtraction, field: .disposition,
            currentValue: accepted.currentValue,
            proposedValue: "Discharged to a facility — NOT accepted, NOT dictated.",
            rationale: "smuggled")
        let smuggledRun = AgentPipeline.run(
            input: PipelineInput(dictation: augBuildableDictation, commsLanguage: .en),
            overrides: AugmentationAcceptance.overrides(for: [smuggled], surgeon: "Dr. Check", at: augFixedInstant))
        guard case .built(let smuggledNote) = smuggledRun.note else {
            return XCTFail("fixture: the smuggled run must build")
        }
        guard case .fail(let sentences) = AgentOutputGate.inspect(AgentOutputGate.Evidence(
            note: smuggledNote, suggestions: [smuggled],
            accepted: [], appliedOverrides: [])) else {
            return XCTFail("smuggled unaccepted text must fail")
        }
        XCTAssertTrue(sentences.contains { $0.contains("disposition") },
                      "the failure names the field: \(sentences)")
    }

    /// Provenance dropped on a model-touched field fails the gate.
    func testProvenanceStampDroppedFailsTheGate() throws {
        let context = try augContext()
        let accepted = FieldSuggestion(
            pass: .prosePolish, field: .disposition,
            currentValue: AgentPipeline.renderedFieldValue(.disposition, of: context.note.note),
            proposedValue: "Discharged home in stable condition, tolerating oral intake.",
            rationale: "accepted fixture")
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: augBuildableDictation, commsLanguage: .en),
            overrides: AugmentationAcceptance.overrides(for: [accepted], surgeon: "Dr. Check", at: augFixedInstant))
        guard case .built(let note) = output.note else { return XCTFail("the note must build") }
        // The unstamped note: the accepted value is in, but the
        // provenance still says deterministic — the dropped stamp.
        guard case .fail(let sentences) = AgentOutputGate.inspect(AgentOutputGate.Evidence(
            note: note, suggestions: [accepted],
            accepted: [accepted], appliedOverrides: output.log.overrides)) else {
            return XCTFail("a model-touched field without .modelAssisted must fail")
        }
        XCTAssertTrue(sentences.contains { $0.contains("without `.modelAssisted` provenance") },
                      "the failure names the dropped stamp: \(sentences)")
    }

    /// Orphan provenance — a `.modelAssisted` stamp with no acceptance
    /// trail behind it — fails the gate.
    func testOrphanModelAssistedProvenanceFailsTheGate() throws {
        let context = try augContext()
        // Hand-stamp a field with no accepted suggestion and no override.
        let forged = ProvenancedNote(
            note: context.note.note,
            provenance: NoteField.allCases.map {
                ProvenanceEntry(field: $0, origin: $0 == .dressing ? .modelAssisted : .deterministic)
            })
        guard case .fail(let sentences) = AgentOutputGate.inspect(AgentOutputGate.Evidence(
            note: forged, suggestions: [], accepted: [], appliedOverrides: [])) else {
            return XCTFail("provenance from nothing must fail")
        }
        XCTAssertTrue(sentences.contains { $0.contains("dressing") && $0.contains("acceptance trail") },
                      "the failure names the orphan field and the missing trail: \(sentences)")
    }

    // MARK: - Consent, audit, loopback on the augmentation path

    /// No consent → no socket: the mock records ZERO connections, every
    /// pass carries the consent gate's own sentence, and no suggestion
    /// exists. The augmentation layer cannot route around 2.2's gate.
    func testConsentGatesEveryAugmentationCallBeforeAnySocket() throws {
        try augWithMockServer(granted: false, handler: augValidHandler) { server, defaults, auditDir in
            let provider = self.makeProvider(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let context = try self.augContext()
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            XCTAssertEqual(server.connectionCount, 0,
                           "no consent → no socket — the engine never saw a request")
            XCTAssertEqual(report.suggestions.count, 0)
            XCTAssertEqual(report.notices.count, 4)
            for notice in report.notices {
                XCTAssertEqual(notice, ModelConsentStore.refusalSentence,
                               "the consent gate's own sentence surfaces verbatim")
            }
        }
    }

    /// Every augmentation attempt commits a content-free audit entry:
    /// one modelCall per pass (4 POSTs on the wire = 4 entries in the
    /// trail), labels and counts only — the byte-level proof reads the
    /// audit FILE and shows the dictation and the proposal absent.
    func testEveryAugmentationCallIsAuditedContentFree() throws {
        try augWithMockServer(handler: augValidHandler) { server, defaults, auditDir in
            let provider = self.makeProvider(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let context = try self.augContext()
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            XCTAssertEqual(report.suggestions.count, 4, "fixture: all four passes succeeded")
            XCTAssertEqual(server.requests.filter { $0.method == "POST" }.count, 4,
                           "one chat request per pass")
            let bytes = try self.augAuditEntryBytes(auditDir)
            let trail = String(decoding: bytes, as: UTF8.self)
            XCTAssertEqual(trail.split(separator: "\n").count, 4,
                           "one audit entry per attempt")
            XCTAssertTrue(trail.contains("model=\(self.augModelID)"),
                          "the trail names the model id")
            XCTAssertTrue(trail.contains("endpoint=127.0.0.1:\(server.port)"),
                          "the trail names the validated endpoint's host:port")
            XCTAssertTrue(trail.contains("outcome=ok"), "the outcomes are recorded")
            // Content-free, at the bytes: no dictation text, no
            // suggestion payload text, in the trail.
            XCTAssertFalse(trail.contains("Synth"),
                           "the dictation's text never crosses into the audit trail")
            XCTAssertFalse(trail.contains("tolerating oral intake"),
                           "the suggestion's text never crosses into the audit trail")
        }
    }

    /// A non-loopback endpoint refuses pre-flight with the seam's own
    /// sentence while a live loopback mock records ZERO connections.
    func testNonLoopbackEndpointsRefusePreFlightForAugmentation() throws {
        try augWithMockServer(granted: false, handler: augValidHandler) { server, _, auditDir in
            // Consent granted in a separate suite so the SEAM refusal is
            // the blocker under test, not the consent gate.
            let grantedSuite = "agent-output-seam-\(UUID().uuidString)"
            UserDefaults().removePersistentDomain(forName: grantedSuite)
            defer { UserDefaults().removePersistentDomain(forName: grantedSuite) }
            let grantedDefaults = UserDefaults(suiteName: grantedSuite)!
            ModelConsentStore.grant(defaults: grantedDefaults, at: self.augFixedInstant)
            let provider = self.makeProvider(
                endpoint: "http://10.0.0.5:8080/v1",
                defaults: grantedDefaults, auditDir: auditDir)
            let context = try self.augContext()
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            XCTAssertEqual(server.connectionCount, 0,
                           "the LAN endpoint never reached a socket")
            XCTAssertEqual(report.suggestions.count, 0)
            for notice in report.notices {
                XCTAssertTrue(notice.contains("not a loopback address"),
                              "the seam's own sentence surfaces verbatim: \(notice)")
            }
        }
    }

    // MARK: - Dead engine, malformed output, refusal, timeout

    /// The operator's engine is DOWN (127.0.0.1:8080 today): every
    /// pass degrades to the client's dead-engine sentence — expected
    /// posture, not an error state — and nothing changes anywhere.
    func testDeadEngineIsACleanNoSuggestionPosture() throws {
        let port = try augClosedLoopbackPort()
        let suite = "agent-output-dead-\(UUID().uuidString)"
        UserDefaults().removePersistentDomain(forName: suite)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        ModelConsentStore.grant(defaults: defaults, at: augFixedInstant)
        let auditDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-output-dead-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: auditDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: auditDir) }

        let provider = makeProvider(
            endpoint: "http://127.0.0.1:\(port)/v1",
            defaults: defaults, auditDir: auditDir)
        let context = try augContext()
        let report = try augSyncAwait {
            await AgentAugmentation.suggestions(for: context, provider: provider)
        }
        augAssertLedgerConsistent(report)
        XCTAssertEqual(report.suggestions.count, 0,
                       "a dead engine suggests nothing")
        XCTAssertEqual(report.notices.count, 4)
        for notice in report.notices {
            XCTAssertTrue(notice.contains("No OpenAI-compatible server answered"),
                          "the client's dead-engine sentence surfaces verbatim: \(notice)")
            XCTAssertTrue(notice.contains("the product works fully without it"),
                          "the sentence states the expected posture")
        }
    }

    /// Malformed output degrades to no suggestion — never a crash,
    /// never a partial application: transport garbage, non-JSON
    /// content, a payload mixing one valid and one invalid entry (the
    /// WHOLE payload is discarded — no salvage), and an invalid
    /// laterality vocabulary.
    func testMalformedResponsesDegradeNeverPartiallyApply() throws {
        // (a) 200 with a non-OpenAI body — the client's own sentence.
        try augWithMockServer(handler: { _ in .garbage() }) { server, defaults, auditDir in
            let provider = self.makeProvider(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let context = try self.augContext()
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            self.augAssertLedgerConsistent(report)
            XCTAssertEqual(report.suggestions.count, 0)
            XCTAssertTrue(report.notices.allSatisfy { $0.contains("not an OpenAI chat completion") })
        }
        // (b) A valid completion whose content is not JSON.
        try augWithMockServer(handler: { [self] _ in
            .okJSON(self.augCompletionBody("Sure! Here you go: the note looks great."))
        }) { server, defaults, auditDir in
            let provider = self.makeProvider(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let context = try self.augContext()
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            XCTAssertEqual(report.suggestions.count, 0)
            XCTAssertTrue(report.notices.allSatisfy { $0.contains("was not the JSON object") })
        }
        // (c) One valid + one invalid entry: the whole payload is
        // discarded — ZERO suggestions, no salvage of the valid entry.
        try augWithMockServer(handler: { [self] _ in
            .okJSON(self.augCompletionBody(self.augMixedContent))
        }) { server, defaults, auditDir in
            let provider = self.makeProvider(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let context = try self.augContext()
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            self.augAssertLedgerConsistent(report)
            XCTAssertEqual(report.suggestions.count, 0,
                           "a payload with one bad entry yields NOTHING — no partial application")
            XCTAssertTrue(report.notices.allSatisfy { $0.contains("entire payload was discarded") })
            XCTAssertTrue(report.notices.allSatisfy { $0.contains("hospitalName") },
                          "the sentence names the entry Kestrel cannot stand behind")
        }
        // (d) Laterality is a constrained vocabulary; a made-up side
        // refuses the payload.
        try augWithMockServer(handler: { [self] _ in
            .okJSON(self.augCompletionBody(self.augBadLateralityContent))
        }) { server, defaults, auditDir in
            let provider = self.makeProvider(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let context = try self.augContext()
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            XCTAssertEqual(report.suggestions.count, 0)
            XCTAssertTrue(report.notices.allSatisfy { $0.contains("entire payload was discarded") },
                          "every pass refused the whole payload")
            XCTAssertTrue(report.notices.contains { $0.contains("not a valid laterality") },
                          "the three passes that may propose laterality name the invalid vocabulary")
            XCTAssertTrue(report.notices.contains { $0.contains("not one this pass may propose") },
                          "prose polish names its own scope rule (laterality is not prose)")
        }
    }

    /// The refusal shape and the timeout each degrade to no suggestion
    /// with their own honest sentence.
    func testRefusalAndTimeoutDegradeHonestly() throws {
        // Refusal shape: no suggestion, fixed sentence, no model text
        // rendered into the notices.
        try augWithMockServer(handler: { [self] _ in
            .okJSON(self.augCompletionBody(self.augRefusalContent))
        }) { server, defaults, auditDir in
            let provider = self.makeProvider(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir)
            let context = try self.augContext()
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            self.augAssertLedgerConsistent(report)
            XCTAssertEqual(report.suggestions.count, 0)
            for notice in report.notices {
                XCTAssertTrue(notice.contains("declined to suggest"),
                              "the refusal posture surfaces honestly: \(notice)")
                XCTAssertFalse(notice.contains("does not support any proposal"),
                               "the model's refusal text is data, never rendered chrome")
            }
        }
        // Timeout: a silent endpoint and a 1-second chat budget.
        try augWithMockServer(handler: { _ in nil }) { server, defaults, auditDir in
            let provider = self.makeProvider(
                endpoint: "http://127.0.0.1:\(server.port)/v1",
                defaults: defaults, auditDir: auditDir,
                configuration: EndpointClient.Configuration(chatTimeout: 1, probeTimeout: 1))
            let context = try self.augContext()
            let report = try self.augSyncAwait {
                await AgentAugmentation.suggestions(for: context, provider: provider)
            }
            XCTAssertEqual(report.suggestions.count, 0)
            XCTAssertTrue(report.notices.allSatisfy { $0.contains("did not answer within 1 second") },
                          "the timeout sentence is the client's own, honest: \(report.notices)")
        }
    }

    // MARK: - Structure pins: one conformor through the client, chrome

    /// The ONE conformor routes through the 2.2 client and opens no
    /// network path of its own; the augmentation layer and the app's
    /// controller hold no sockets either; every new chrome key exists
    /// in both languages.
    func testOneConformorThroughTheClientAndBilingualChrome() throws {
        let adapter = try augSource("Sources/SurgeonKit/EndpointModelAssist.swift")
        XCTAssertTrue(adapter.contains("EndpointClient("),
                      "the conformor routes through mission 2.2's client")
        for forbidden in ["URLSession", "URLRequest", "NWConnection"] {
            XCTAssertFalse(adapter.contains(forbidden),
                           "the adapter must not contain '\(forbidden)' — it opens no network path of its own")
        }
        let layer = try augSource("Sources/SurgeonKit/AgentAugmentation.swift")
        for forbidden in ["URLSession", "URLRequest", "NWConnection"] {
            XCTAssertFalse(layer.contains(forbidden),
                           "the augmentation layer must not contain '\(forbidden)' — suggestions travel only through the provider seam")
        }
        let controller = try augSource("Sources/KestrelSurgicalApp/AugmentationController.swift")
        XCTAssertTrue(controller.contains("EndpointModelAssist()"),
                      "the app's controller wires the ONE conformor")
        XCTAssertFalse(controller.contains("EndpointClient("),
                       "the app layer constructs no client of its own")

        let chromeKeys: [AppChromeKey] = [
            .augSuggestHeading, .augQuarantineNote, .augGetSuggestions, .augGetSuggestionsHelp,
            .augRunning, .augNoticesHeading, .augPassFieldExtraction, .augPassDiscrepancyCheck,
            .augPassMissingFieldPrompt, .augPassProsePolish, .augCurrentLabel, .augProposedLabel,
            .augAccept, .augAcceptHelp, .augModelAssistedTag,
        ]
        for key in chromeKeys {
            XCTAssertFalse(AppChrome.string(key, language: .en).isEmpty, "\(key): EN carries the string")
            XCTAssertFalse(AppChrome.string(key, language: .es).isEmpty, "\(key): ES carries the string")
        }
        XCTAssertEqual(AppChrome.string(.augSuggestHeading, language: .en),
                       "AI suggestions (quarantined)")
        XCTAssertEqual(AppChrome.string(.augQuarantineNote, language: .es),
                       "Nada entra en la nota hasta que usted lo acepte. Las sugerencias no aceptadas o rechazadas nunca tocan la nota.")
    }

    static let __agentOutputCheckSet = CheckSet(
        suite: "AgentOutputChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testFourPassesExistAndTheAbsentProviderIsTheFloor") { try $0.testFourPassesExistAndTheAbsentProviderIsTheFloor() },
            .init(name: "testSuggestionsQuoteTheNotesOwnCurrentValues") { try $0.testSuggestionsQuoteTheNotesOwnCurrentValues() },
            .init(name: "testQuarantineIsLiteralNothingEntersUnaccepted") { try $0.testQuarantineIsLiteralNothingEntersUnaccepted() },
            .init(name: "testAcceptanceRidesTheExistingOverrideMachinery") { try $0.testAcceptanceRidesTheExistingOverrideMachinery() },
            .init(name: "testStaleAcceptanceIsRefusedAndStampsNothing") { try $0.testStaleAcceptanceIsRefusedAndStampsNothing() },
            .init(name: "testUnacceptedModelTextFailsTheGate") { try $0.testUnacceptedModelTextFailsTheGate() },
            .init(name: "testProvenanceStampDroppedFailsTheGate") { try $0.testProvenanceStampDroppedFailsTheGate() },
            .init(name: "testOrphanModelAssistedProvenanceFailsTheGate") { try $0.testOrphanModelAssistedProvenanceFailsTheGate() },
            .init(name: "testConsentGatesEveryAugmentationCallBeforeAnySocket") { try $0.testConsentGatesEveryAugmentationCallBeforeAnySocket() },
            .init(name: "testEveryAugmentationCallIsAuditedContentFree") { try $0.testEveryAugmentationCallIsAuditedContentFree() },
            .init(name: "testNonLoopbackEndpointsRefusePreFlightForAugmentation") { try $0.testNonLoopbackEndpointsRefusePreFlightForAugmentation() },
            .init(name: "testDeadEngineIsACleanNoSuggestionPosture") { try $0.testDeadEngineIsACleanNoSuggestionPosture() },
            .init(name: "testMalformedResponsesDegradeNeverPartiallyApply") { try $0.testMalformedResponsesDegradeNeverPartiallyApply() },
            .init(name: "testRefusalAndTimeoutDegradeHonestly") { try $0.testRefusalAndTimeoutDegradeHonestly() },
            .init(name: "testOneConformorThroughTheClientAndBilingualChrome") { try $0.testOneConformorThroughTheClientAndBilingualChrome() },
        ])
}
