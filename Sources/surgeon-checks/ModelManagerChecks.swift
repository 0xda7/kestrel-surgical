// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Darwin
import Foundation
@testable import SurgeonKit

// Mission 2.4 checks — the Model Manager gate. The exit demo is "pick a
// model; the badge shows its gate status," and the manager's whole job
// is honest artifact management — so the gate proves exactly the
// honesty claims:
//
// - the catalog is CHECK-PINNED DATA with exact artifact pins: unique
//   ids, 64-hex digests, revision-pinned https URLs, and the NER
//   entry's digests IDENTICAL to the pins NERModelChecks and OPERATOR-
//   MANUAL §7 have carried since ADR-004;
// - downloads are OPERATOR-INITIATED ONLY: constructing the store and
//   reading states performs zero network activity (proven against a
//   real socket that would have counted any connection), and the
//   catalog/guidance sources carry no network constructs;
// - every download ATTEMPT is audited content-free against a
//   check-owned REAL mock HTTP server on 127.0.0.1 (real TCP,
//   ephemeral port, recording every request — the EndpointClientChecks
//   pattern): entry id, file, HOST ONLY, byte counts, received digest,
//   outcome — the URL and the artifact CONTENT are provably absent
//   from the audit file's raw bytes;
// - sha256 verification is real: correct bytes install atomically
//   (staging never survives as installed), corrupt bytes are REFUSED
//   with a sentence and never installed, and a stale .partial is
//   never treated as installed — a restart is clean;
// - badges tell only the truth: the NER badge reads exactly "not yet
//   primary" against the pinned G2 facts (engine 1.000, augmented
//   1.000 — a tie; hard corpus pending), instruct badges are "not
//   evaluated", and NO badge status exists that could claim a passed
//   or primary eval — because none has;
// - VRAM/RAM guidance is honest: on the real machine's shape (32 GB,
//   CPU-only — no usable LLM GPU on this Intel Mac) it says CPU-only
//   and slow, and on a small machine it calls 7B/8B IMPRACTICAL
//   instead of listing them.
//
// The gate NEVER downloads from the pinned real URLs and never
// downloads multi-gigabyte artifacts: the mock server serves small
// deterministic fixtures through the REAL downloader — the full path
// (fetch → stage → verify → atomic install → audit) is what runs.
//
// Fixture helpers are file-scope (uniquely named) so this suite adds
// only its check methods to SurgeonChecks — the house convention every
// suite file follows.

// MARK: - File-scope fixtures

/// The async→sync bridge's mailbox. File-scope because Swift refuses a
/// generic type nested inside a generic function.
private final class ModelSyncBox<T>: @unchecked Sendable {
    var value: T?
}

/// Lowercase-hex SHA-256 of data — the digest form of every catalog pin.
private func modelSHA256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func modelChecksSource(_ relative: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
}

/// Deterministic fixture bytes — never the real artifacts.
private func modelFixtureBytes(count: Int, seed: UInt8) -> Data {
    Data((0..<count).map { UInt8((seed &+ UInt8(truncatingIfNeeded: $0)) & 0xFF) })
}

/// The canary planted in fixture bytes: a byte sequence the audit
/// trail must provably never carry (the content-free proof).
private let modelContentCanary = "CANARY-ARTIFACT-CONTENT-NEVER-IN-AUDIT"

/// The three digests NERModelChecks and OPERATOR-MANUAL §7 pin —
/// restated here so the catalog cannot drift from the gate's own NER
/// pins without this suite going red.
private let modelNERPinnedDigests: [String: String] = [
    "model.onnx": "09d2eee113d30e44e8b4d8b43f53d3d93060002ea1331afd435086bf3ec81247",
    "tokenizer.json": "cb374d6bc042c22455946f4e09a89d29882a199dfaf8fb25be00dc8b8857a448",
    "id2label.json": "40f57c6fa3d84775c7d3cd58d6ef3c4736250261f08572cbbaef1290b577c898",
]

private let modelFixedInstant = Date(timeIntervalSince1970: 1_770_045_000)

/// The check-owned mock artifact server: a REAL HTTP server bound to
/// 127.0.0.1 on an ephemeral port, serving GET from a path→bytes table
/// the check configures. The downloader under test opens real TCP
/// connections to it; the server records every request.
private final class MockArtifactServer {
    struct Request {
        let method: String
        let path: String
    }

    private let lock = NSLock()
    private var bodies: [String: Data]
    private var recordedRequests: [Request] = []
    private var recordedConnections = 0
    private var listenerFD: Int32 = -1
    private var stopped = false
    private let serveQueue = DispatchQueue(label: "kestrel-checks.mock-artifacts")
    let port: UInt16

    init(bodies: [String: Data]) throws {
        self.bodies = bodies

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw CheckAssertionError(message: "mock server: socket() failed: \(String(cString: strerror(errno)))")
        }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0 // ephemeral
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

    /// Replace what a path serves — the corrupt-bytes lever.
    func override(path: String, body: Data) {
        lock.lock(); defer { lock.unlock() }
        bodies[path] = body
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

        // Headers: read until the blank line (GETs carry no body).
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 65_536)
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

        let request = Request(method: String(parts[0]), path: String(parts[1]))
        lock.lock(); recordedRequests.append(request); lock.unlock()

        lock.lock()
        let body = bodies[request.path]
        lock.unlock()
        guard let body else { return } // unknown path: the connection just closes

        var head = "HTTP/1.1 200 OK\r\n"
        head += "Content-Type: application/octet-stream\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Connection: close\r\n\r\n"
        var out = Data(head.utf8)
        out.append(body)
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

/// One fixture catalog entry whose files point at the mock server and
/// are pinned to the digests of the given bytes.
private func modelFixtureEntry(id: String, port: UInt16, files: [(name: String, bytes: Data)]) -> ModelCatalogEntry {
    ModelCatalogEntry(
        id: id,
        name: "Fixture \(id)",
        kind: .instructLLM,
        quantization: "Q4_K_M GGUF",
        parameterCountMillions: 1,
        contextWindowTokens: 4_096,
        estimatedRAMBytes: files.reduce(0) { $0 + $1.bytes.count } + 1_073_741_824,
        license: "Apache-2.0",
        files: files.map { file in
            ModelCatalogFile(
                name: file.name,
                byteCount: file.bytes.count,
                sha256: modelSHA256Hex(file.bytes),
                sourceURL: URL(string: "http://127.0.0.1:\(port)/\(file.name)")!)
        },
        badge: ModelGateBadge(
            gate: "—",
            status: .notEvaluated,
            label: "not evaluated",
            evidence: "fixture: no eval"))
}

private func modelStore(catalog: [ModelCatalogEntry], root: URL, auditDir: URL) -> ModelArtifactStore {
    ModelArtifactStore(
        catalog: catalog,
        directory: root,
        audit: AuditLogStore(directory: auditDir),
        now: { modelFixedInstant },
        configuration: .init(downloadTimeout: 15))
}

/// A fresh install root + audit directory pair, torn down afterwards.
private func withModelDirectories(_ body: (URL, URL) throws -> Void) rethrows {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("model-manager-\(UUID().uuidString)", isDirectory: true)
    let auditDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("model-manager-audit-\(UUID().uuidString)", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: auditDir)
    }
    try body(root, auditDir)
}

/// One mock server (serving `bodies` by path) plus a fresh install
/// root and audit directory, torn down afterwards.
private func withModelMockServer(bodies: [String: Data] = [:],
                                 _ body: (MockArtifactServer, URL, URL) throws -> Void) rethrows {
    guard let server = try? MockArtifactServer(bodies: bodies) else {
        XCTFail("fixture setup: the mock artifact server must bind")
        return
    }
    defer { server.stop() }
    try withModelDirectories { root, auditDir in
        try body(server, root, auditDir)
    }
}

private func modelSyncAwait<T>(_ body: @escaping () async -> T) throws -> T {
    let box = ModelSyncBox<T>()
    let semaphore = DispatchSemaphore(value: 0)
    Task {
        box.value = await body()
        semaphore.signal()
    }
    semaphore.wait()
    return try XCTUnwrap(box.value, "the async bridge must complete before returning")
}

private func modelRawAuditBytes(_ auditDir: URL) throws -> Data {
    try Data(contentsOf: auditDir.appendingPathComponent("entries.jsonl"))
}

// MARK: - The suite

extension SurgeonChecks {

    // MARK: - AC1: check-pinned catalog integrity

    /// The catalog is static, well-formed, exact-pinned data: ≥5
    /// curated entries; unique ids; every file pinned with a lowercase
    /// 64-hex SHA-256, a positive byte count, and an https
    /// revision-pinned URL (…/resolve/<40-hex>/…); the NER entry's
    /// three long-pinned digests identical to NERModelChecks'/OPERATOR-
    /// MANUAL §7's; and the catalog/guidance sources carry no network
    /// constructs — a catalog that scrapes would be a different product.
    func testCatalogIsCheckPinnedDataWithExactArtifactPins() throws {
        let entries = ModelCatalog.pinned
        XCTAssertGreaterThanOrEqual(entries.count, 5,
                                    "the mission curates the 3–8B instruct class plus the NER artifact — at least five entries")
        XCTAssertEqual(Set(entries.map(\.id)).count, entries.count, "catalog ids are unique")

        let hex64 = try NSRegularExpression(pattern: "^[0-9a-f]{64}$")
        let revision40 = try NSRegularExpression(pattern: "/resolve/[0-9a-f]{40}/")
        for entry in entries {
            XCTAssertFalse(entry.name.isEmpty, "\(entry.id): a name the operator reads")
            XCTAssertFalse(entry.quantization.isEmpty, "\(entry.id): quantization is part of the honest story")
            XCTAssertFalse(entry.license.isEmpty, "\(entry.id): the license is stated, never implied")
            XCTAssertTrue(entry.parameterCountMillions > 0, "\(entry.id): parameter count pinned")
            XCTAssertTrue(entry.totalByteCount > 0, "\(entry.id): disk size pinned")
            XCTAssertTrue(entry.estimatedRAMBytes > entry.totalByteCount,
                          "\(entry.id): the RAM estimate is files plus serving overhead")
            for file in entry.files {
                XCTAssertTrue(hex64.firstMatch(in: file.sha256, range: NSRange(file.sha256.startIndex..., in: file.sha256)) != nil,
                              "\(entry.id)/\(file.name): the pin is a lowercase 64-hex SHA-256")
                XCTAssertEqual(file.sourceURL.scheme, "https",
                               "\(entry.id)/\(file.name): source URLs are https")
                let path = file.sourceURL.path
                XCTAssertTrue(revision40.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) != nil,
                              "\(entry.id)/\(file.name): the URL pins an exact upstream revision — a digest must never float")
                XCTAssertTrue(file.byteCount > 0, "\(entry.id)/\(file.name): byte count pinned")
            }
        }

        // The NER correspondence: the catalog's pins for the three
        // long-pinned files are IDENTICAL to the gate's own NER pins.
        let ner = try XCTUnwrap(ModelCatalog.entry(id: "openmed-pii-liteclinical-small-66m"))
        XCTAssertEqual(ner.kind, .nerClassifier)
        XCTAssertEqual(ner.files.count, 5, "the full ADR-004 artifact, all five files pinned")
        let byName = Dictionary(uniqueKeysWithValues: ner.files.map { ($0.name, $0.sha256) })
        for (name, pinned) in modelNERPinnedDigests {
            XCTAssertEqual(byName[name], pinned,
                           "the catalog's NER pin for \(name) must equal NERModelChecks'/OPERATOR-MANUAL §7's pin")
        }
        XCTAssertNil(ner.contextWindowTokens,
                     "a token classifier carries no context-window claim — nil is the honest value")

        // Static data, not a live scrape: no network constructs in the
        // catalog or guidance sources (URLs as DATA are fine; fetching
        // is the store's one explicit operator-initiated path).
        let catalogSource = try modelChecksSource("Sources/SurgeonKit/ModelCatalog.swift")
        let guidanceSource = try modelChecksSource("Sources/SurgeonKit/ModelHardwareGuidance.swift")
        for fileSource in [catalogSource, guidanceSource] {
            for symbol in ["URLSession", "dataTask", "downloadTask", "download(", "NWConnection", "CFNetwork", "socket("] {
                XCTAssertFalse(fileSource.contains(symbol),
                               "the catalog/guidance are pinned data — '\(symbol)' belongs to the store's one download path, never here")
            }
        }
    }

    // MARK: - AC2: verified download, atomic install

    /// The happy path against the REAL downloader and a REAL local HTTP
    /// server: both files fetched with GET, installed only after their
    /// full digests verify, staging gone, the live phases honest
    /// (downloading then verifying per file), and the attempt audited.
    func testVerifiedDownloadInstallsVerifiedArtifactsAtomically() throws {
        let fileA = modelFixtureBytes(count: 4_096, seed: 11)
        let fileB = modelFixtureBytes(count: 511, seed: 77)
        try withModelMockServer(bodies: ["/alpha.gguf": fileA, "/beta.json": fileB]) { server, root, auditDir in
            let entry = modelFixtureEntry(id: "happy", port: server.port,
                                          files: [("alpha.gguf", fileA), ("beta.json", fileB)])
            let store = modelStore(catalog: [entry], root: root, auditDir: auditDir)
            XCTAssertEqual(store.state(of: entry), .absent, "before the operator acts: absent")

            var phases: [ModelArtifactPhase] = []
            let result = try modelSyncAwait {
                await store.download(entry) { phases.append($0) }
            }
            guard case .success(let state) = result else {
                XCTFail("the verified download must succeed against the serving mock: \(result)")
                return
            }
            XCTAssertEqual(state, .verifiedReady)
            XCTAssertEqual(store.state(of: entry), .verifiedReady,
                           "disk-derived state agrees with the download's answer")

            // The wire: exactly one GET per file, by name.
            let requests = server.requests
            XCTAssertEqual(requests.map(\.path), ["/alpha.gguf", "/beta.json"])
            XCTAssertTrue(requests.allSatisfy { $0.method == "GET" })

            // The install: exact bytes at the final paths, no staging left.
            let dir = store.installDirectory(of: entry)
            XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("alpha.gguf")), fileA)
            XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("beta.json")), fileB)
            let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            XCTAssertEqual(Set(leftovers), ["alpha.gguf", "beta.json"],
                           "atomic install leaves nothing staged — a .partial never survives as installed")

            // The live phases were honest: downloading before verifying,
            // for every file.
            XCTAssertEqual(phases.count, 4, "two phases per file (downloading, verifying), got \(phases)")
            if phases.count == 4 {
                guard case .downloading = phases[0], case .verifying = phases[1],
                      case .downloading = phases[2], case .verifying = phases[3] else {
                    XCTFail("phases must interleave downloading→verifying per file, got \(phases)")
                    return
                }
            }

            // The audit: one content-free entry per file attempt.
            let raw = try modelRawAuditBytes(auditDir)
            XCTAssertTrue(raw.contains("outcome=installed".data(using: .utf8)!),
                          "each verified install is audited")
        }
    }

    /// Corrupt bytes are refused — never installed, never "repaired":
    /// the refusal is a sentence naming the file, the corrupt file
    /// never lands at its final path, staging is discarded, the
    /// refusal is STILL audited, and a corrupt file placed by hand is
    /// refused just as loudly.
    func testCorruptArtifactsAreRefusedAndNeverInstalled() throws {
        let good = modelFixtureBytes(count: 300, seed: 3)
        var pinnedBad = modelFixtureBytes(count: 300, seed: 9)
        pinnedBad.replaceSubrange(0..<modelContentCanary.utf8.count, with: Data(modelContentCanary.utf8))
        let servedBad = modelFixtureBytes(count: 300, seed: 200) // what the wire actually delivers
        try withModelMockServer(bodies: ["/good.gguf": good, "/bad.gguf": servedBad]) { server, root, auditDir in
            // The entry pins pinnedBad's digest; the server serves
            // servedBad for the same path — the mismatch is the point.
            let entry = modelFixtureEntry(id: "corrupt", port: server.port,
                                          files: [("good.gguf", good), ("bad.gguf", pinnedBad)])

            let store = modelStore(catalog: [entry], root: root, auditDir: auditDir)
            let result = try modelSyncAwait { await store.download(entry) }
            guard case .failure(.corruptRefused(let sentence)) = result else {
                XCTFail("a digest mismatch must be refused, got: \(result)")
                return
            }
            XCTAssertTrue(sentence.contains("refused"), "the refusal says refused")
            XCTAssertTrue(sentence.contains("bad.gguf"), "the refusal names the file")
            XCTAssertTrue(sentence.contains("Nothing was installed"), "the refusal states the outcome")

            let dir = store.installDirectory(of: entry)
            let installed = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            XCTAssertFalse(installed.contains("bad.gguf"),
                           "the corrupt file is never installed")
            XCTAssertTrue(installed.contains("good.gguf"),
                          "the file that verified before the refusal stays installed — atomic per file")
            XCTAssertFalse(installed.contains(where: { $0.hasSuffix(".partial") }),
                           "staging is discarded, never left behind")

            // The refusal is still an event worth auditing.
            let raw = try modelRawAuditBytes(auditDir)
            XCTAssertTrue(raw.contains("outcome=corrupt-refused".data(using: .utf8)!),
                          "the corrupt refusal is audited like every attempt")

            // A corrupt file placed by hand (operator error, disk rot)
            // is refused just as loudly — never shown as ready.
            try servedBad.write(to: dir.appendingPathComponent("bad.gguf"))
            guard case .corruptRefused(let diskSentence) = store.state(of: entry) else {
                XCTFail("a present-but-mismatched file must read as corrupt-refused, got \(store.state(of: entry))")
                return
            }
            XCTAssertTrue(diskSentence.contains("bad.gguf"))
        }
    }

    /// A stale .partial never counts as installed, and a restart is
    /// clean: the stale staging file is discarded and re-fetched.
    func testStalePartialIsNeverInstalledAndRestartIsClean() throws {
        let bytes = modelFixtureBytes(count: 700, seed: 42)
        try withModelMockServer(bodies: ["/model.gguf": bytes]) { server, root, auditDir in
            let entry = modelFixtureEntry(id: "restart", port: server.port,
                                          files: [("model.gguf", bytes)])
            let store = modelStore(catalog: [entry], root: root, auditDir: auditDir)

            // An interrupted download's residue: garbage staging bytes.
            let dir = store.installDirectory(of: entry)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data("interrupted mid-flight garbage".utf8)
                .write(to: dir.appendingPathComponent("model.gguf.partial"))
            XCTAssertEqual(store.state(of: entry), .downloading,
                           "a staged partial reads as downloading — an install in flight or interrupted")

            // The operator restarts: clean re-fetch over the residue.
            let result = try modelSyncAwait { await store.download(entry) }
            guard case .success = result else {
                XCTFail("a restart over a stale partial must succeed cleanly, got: \(result)")
                return
            }
            XCTAssertEqual(store.state(of: entry), .verifiedReady)
            XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("model.gguf")), bytes,
                           "the installed bytes are the verified fetch, not the residue")
            let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            XCTAssertEqual(Set(leftovers), ["model.gguf"],
                           "the stale partial is gone — nothing staged survives")
        }
    }

    // MARK: - AC1/2: states derive from disk across the lifecycle

    /// The whole lifecycle from the filesystem's point of view,
    /// including the operator-managed placement path: a directory the
    /// operator fills by hand with VERIFIED bytes reads as
    /// verified-ready (placement is manual, judgement is by digest).
    func testStatesDeriveFromDiskAcrossTheWholeLifecycle() throws {
        try withModelDirectories { root, auditDir in
            let bytes = modelFixtureBytes(count: 128, seed: 5)
            let entry = modelFixtureEntry(id: "states", port: 1, files: [("f.gguf", bytes)])
            let store = modelStore(catalog: [entry], root: root, auditDir: auditDir)

            // Empty root: absent — and reading states opened no sockets
            // (there is no server; there must also be no code path).
            XCTAssertEqual(store.state(of: entry), .absent)

            // Operator-managed placement: verified bytes, placed by hand.
            let dir = store.installDirectory(of: entry)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            XCTAssertEqual(store.state(of: entry), .absent,
                           "some-but-not-all files is not ready")
            try bytes.write(to: dir.appendingPathComponent("f.gguf"))
            XCTAssertEqual(store.state(of: entry), .verifiedReady,
                           "hand-placed verified bytes read as verified-ready — judged by digest alone")

            // Disk rot on an installed artifact: refused, named, loud.
            try Data("rot".utf8).write(to: dir.appendingPathComponent("f.gguf"))
            guard case .corruptRefused(let sentence) = store.state(of: entry) else {
                XCTFail("a mismatched installed file must refuse, not degrade silently")
                return
            }
            XCTAssertTrue(sentence.contains("f.gguf"), "the sentence names the offending file")
        }
    }

    // MARK: - Operator-initiated only; audit is content-free

    /// No network without the operator: constructing the store and
    /// reading every state leaves a REAL listening server with ZERO
    /// connections, and the app layer still performs no networking of
    /// its own (the pane drives the SurgeonKit store).
    func testNoNetworkUnlessTheOperatorInitiates() throws {
        let bytes = modelFixtureBytes(count: 64, seed: 8)
        try withModelMockServer(bodies: ["/q.gguf": bytes]) { server, root, auditDir in
            let entry = modelFixtureEntry(id: "quiet", port: server.port, files: [("q.gguf", bytes)])
            let store = modelStore(catalog: [entry], root: root, auditDir: auditDir)

            // Construct + full state sweep + catalog lookup.
            _ = ModelCatalog.pinned.map { store.state(of: $0) }
            XCTAssertEqual(store.state(of: entry), .absent)
            XCTAssertEqual(server.connectionCount, 0,
                           "state reads and construction must open ZERO sockets — downloads happen only when the operator clicks")

            // Source pins: the app layer performs no networking of its
            // own; the pane drives the store.
            let pane = try modelChecksSource("Sources/KestrelSurgicalApp/ModelManagerPaneView.swift")
            XCTAssertTrue(pane.contains("ModelArtifactStore"), "the pane drives the SurgeonKit store")
            XCTAssertFalse(pane.contains("URLSession"),
                           "the app layer performs no networking of its own — the store owns transport")
            let app = try modelChecksSource("Sources/KestrelSurgicalApp/KestrelSurgicalApp.swift")
            XCTAssertTrue(app.contains("SettingsTabsView(ner:"),
                          "Settings hosts the Model Manager tab, threading the shared NER controller (post-2.6 merge truth)")
        }
    }

    /// The download audit is content-free at the byte level: the raw
    /// audit FILE carries the labels and counts (entry id, file, host,
    /// bytes, sha256, outcome) and provably NOT the URL (path or
    /// query — tokens ride in those) nor the artifact CONTENT.
    func testDownloadAuditIsContentFree() throws {
        var bytes = modelFixtureBytes(count: 999, seed: 21)
        bytes.replaceSubrange(0..<modelContentCanary.utf8.count, with: Data(modelContentCanary.utf8))
        try withModelMockServer(bodies: ["/audit.gguf": bytes]) { server, root, auditDir in
            let entry = modelFixtureEntry(id: "audited", port: server.port,
                                          files: [("audit.gguf", bytes)])
            let store = modelStore(catalog: [entry], root: root, auditDir: auditDir)
            let result = try modelSyncAwait { await store.download(entry) }
            guard case .success = result else {
                XCTFail("fixture: the verified download must succeed, got: \(result)")
                return
            }

            let raw = try modelRawAuditBytes(auditDir)
            let text = String(decoding: raw, as: UTF8.self)
            // Present: labels and counts only.
            XCTAssertTrue(text.contains("modelDownload"), "the kind is the new modelDownload kind")
            XCTAssertTrue(text.contains("entry=audited"), "the entry id is a label")
            XCTAssertTrue(text.contains("file=audit.gguf"), "the file name is a label")
            XCTAssertTrue(text.contains("host=127.0.0.1"), "the host is recorded — host only")
            XCTAssertTrue(text.contains("bytes=999"), "the received byte count is recorded")
            XCTAssertTrue(text.contains("sha256="), "the received digest is recorded")
            XCTAssertTrue(text.contains("outcome=installed"), "the outcome is recorded")
            // Provably absent: the URL (path/query — tokens ride there)
            // and the artifact content (the canary rides IN the file).
            XCTAssertFalse(text.contains("http://"), "the URL never crosses into the audit trail")
            XCTAssertFalse(text.contains("resolve/"), "no path fragment crosses into the audit trail")
            XCTAssertFalse(raw.contains(Data(modelContentCanary.utf8)),
                           "artifact CONTENT never crosses into the audit trail — the canary rode in the file")

            // The chain the entry landed in still proves itself.
            let loaded = AuditLogStore(directory: auditDir).load()
            guard case .success(let log) = loaded else {
                XCTFail("the audit store must load and verify after a download: \(loaded)")
                return
            }
            XCTAssertTrue(log.log.entries.contains { $0.kind == .modelDownload })
            guard case .success = log.log.verify() else {
                XCTFail("the chain must re-prove with the new kind")
                return
            }
        }
    }

    // MARK: - AC4: badges tell only the truth

    /// Badge truthfulness against the pinned eval facts: the NER badge
    /// reads exactly "not yet primary" on the real G2 numbers (a tie,
    /// hard corpus pending), every instruct badge is "not evaluated",
    /// and the status enum admits NO case that could claim a passed or
    /// primary eval — because no model has earned one.
    func testBadgesClaimOnlyEvalsThatExist() throws {
        // The enum itself is closed to the truth.
        XCTAssertEqual(ModelGateBadgeStatus.allCases.map(\.rawValue).sorted(),
                       ["notEvaluated", "notYetPrimary"],
                       "no badge status may claim a passed or primary eval — none exists today")

        let ner = try XCTUnwrap(ModelCatalog.entry(id: "openmed-pii-liteclinical-small-66m"))
        XCTAssertEqual(ner.badge.gate, "G2")
        XCTAssertEqual(ner.badge.status, .notYetPrimary)
        XCTAssertEqual(ner.badge.label, "not yet primary",
                       "the mission's example badge, verbatim")
        XCTAssertTrue(ner.badge.evidence.contains("1.000"),
                      "the evidence carries the real corpus numbers")
        XCTAssertTrue(ner.badge.evidence.contains("pending"),
                      "the evidence names what is still pending")

        for entry in ModelCatalog.pinned where entry.kind == .instructLLM {
            XCTAssertEqual(entry.badge.status, .notEvaluated,
                           "\(entry.id): no instruct model has been evaluated — the badge claims nothing")
            XCTAssertEqual(entry.badge.label, "not evaluated")
            XCTAssertTrue(entry.badge.evidence.contains("No G-gate eval exists"),
                          "\(entry.id): the evidence says plainly that no eval exists")
            XCTAssertFalse(entry.badge.evidence.contains("beats"),
                           "\(entry.id): a badge may not claim a beaten eval that doesn't exist")
        }
    }

    // MARK: - AC3: honest VRAM/RAM guidance

    /// Guidance honesty on both machine shapes: the real machine (32
    /// GB, CPU-only — this Intel Mac's GPUs cannot serve llama-class
    /// inference) gets CPU-only candor with numbers, never a naked
    /// listing; an 8 GB machine hears that 7B/8B are IMPRACTICAL.
    func testVRAMGuidanceIsHonestAgainstRealAndSmallMachines() throws {
        // The real machine's verified shape (2019 Intel MacBook Pro:
        // 32 GiB, 8 cores, AMD 5500M — Metal 3 on paper, CPU-only for
        // LLMs in practice).
        let real = HostMachineProfile(
            physicalRAMBytes: 34_359_738_368, cpuCoreCount: 8,
            gpuName: "Intel/AMD discrete GPU — not usable for LLM inference on macOS",
            gpuUsableForLLM: false)
        let ner = try XCTUnwrap(ModelCatalog.entry(id: "openmed-pii-liteclinical-small-66m"))
        XCTAssertEqual(ner.guidance(for: real).verdict, .practical,
                       "the 66M classifier is genuinely practical on this machine")

        for entry in ModelCatalog.pinned where entry.kind == .instructLLM {
            let guidance = entry.guidance(for: real)
            XCTAssertEqual(guidance.verdict, .slowButWorkable,
                           "\(entry.id): on the real machine every instruct entry is slow-but-workable — never 'practical', it is CPU-only")
            XCTAssertTrue(guidance.detail.contains("CPU-ONLY"),
                          "\(entry.id): the sentence says CPU-only explicitly")
            XCTAssertTrue(guidance.detail.contains("32"),
                          "\(entry.id): the sentence names the machine's RAM")
        }

        // A small machine: 8 GiB, same CPU-only truth. The 7B/8B
        // entries must be called IMPRACTICAL — stated, not listed.
        let small = HostMachineProfile(
            physicalRAMBytes: 8 * 1_073_741_824, cpuCoreCount: 4,
            gpuName: "Intel iGPU", gpuUsableForLLM: false)
        for entry in ModelCatalog.pinned where entry.kind == .instructLLM {
            let guidance = entry.guidance(for: small)
            if entry.parameterCountMillions >= 7_000 {
                XCTAssertEqual(guidance.verdict, .impractical,
                               "\(entry.id): a 7B/8B working set on 8 GiB is impractical — the guidance must say so")
                XCTAssertTrue(guidance.detail.contains("Impractical"))
                XCTAssertTrue(guidance.detail.contains("Do not download"))
            } else {
                XCTAssertEqual(guidance.verdict, .slowButWorkable,
                               "\(entry.id): the 3B still fits 8 GiB — slow but workable, honestly")
            }
        }
        // And on a GPU-capable machine the candor flips honestly.
        let apple = HostMachineProfile(
            physicalRAMBytes: 34_359_738_368, cpuCoreCount: 10,
            gpuName: "Apple GPU (unified memory)", gpuUsableForLLM: true)
        let qwen = try XCTUnwrap(ModelCatalog.entry(id: "qwen2.5-7b-instruct-q4km"))
        XCTAssertEqual(qwen.guidance(for: apple).verdict, .practical,
                       "a machine whose GPU can serve LLMs gets the honest upgrade")

        // The real-machine probe agrees with the pinned shape's honesty
        // on this build platform (Intel: CPU-only for LLMs).
        #if arch(x86_64)
        XCTAssertEqual(HostMachineProfile.current().gpuUsableForLLM, false)
        #endif
    }

    // MARK: - AC5: chrome + the surface reads it

    /// The new chrome exists in both languages and the pane actually
    /// reads it; the states render from the table, the badge and
    /// guidance sentences render as data (the engine-vocabulary
    /// doctrine).
    func testModelManagerChromeAndPaneReadIt() throws {
        let keys: [AppChromeKey] = [
            .settingsModelsTab, .settingsInferenceTab, .modelsIntro,
            .modelsDownloadButton, .modelsStateAbsent, .modelsStateDownloading,
            .modelsStateVerifying, .modelsStateVerifiedReady,
            .modelsStateCorruptRefusedPrefix, .modelsPathNote, .modelsBadgeHeading,
            .modelsSpecFormat, .modelsSpecFormatNoContext,
        ]
        for key in keys {
            XCTAssertFalse(AppChrome.string(key, language: .en).isEmpty,
                           "appChrome.\(key.rawValue): EN present")
            XCTAssertFalse(AppChrome.string(key, language: .es).isEmpty,
                           "appChrome.\(key.rawValue): ES present")
        }

        let pane = try modelChecksSource("Sources/KestrelSurgicalApp/ModelManagerPaneView.swift")
        for needle in ["chrome.s(.modelsIntro)", "chrome.s(.modelsDownloadButton)",
                       "chrome.s(.modelsStateVerifiedReady)", "chrome.s(.modelsPathNote)"] {
            XCTAssertTrue(pane.contains(needle),
                          "the pane reads its chrome: \(needle)")
        }
        XCTAssertTrue(pane.contains("entry.badge.label"),
                      "the badge's pinned label is rendered as data — it is eval truth, not chrome")
        XCTAssertTrue(pane.contains("guidance(for:"),
                      "the guidance verdict is rendered from the entry against the machine profile")
    }

    // MARK: - Suite registration
    //
    // NOT registered in main.swift — the parallel-merge protocol holds
    // main.swift for the supervisor. The registration line (append to
    // the registry, after __endpointClientCheckSet):
    //
    //     SurgeonChecks.__modelManagerCheckSet,
    //
    // is recorded in .agents/missions/2026-10-16-model-manager/journal.md.

    static let __modelManagerCheckSet = CheckSet(
        suite: "ModelManagerChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testCatalogIsCheckPinnedDataWithExactArtifactPins") { try $0.testCatalogIsCheckPinnedDataWithExactArtifactPins() },
            .init(name: "testVerifiedDownloadInstallsVerifiedArtifactsAtomically") { try $0.testVerifiedDownloadInstallsVerifiedArtifactsAtomically() },
            .init(name: "testCorruptArtifactsAreRefusedAndNeverInstalled") { try $0.testCorruptArtifactsAreRefusedAndNeverInstalled() },
            .init(name: "testStalePartialIsNeverInstalledAndRestartIsClean") { try $0.testStalePartialIsNeverInstalledAndRestartIsClean() },
            .init(name: "testStatesDeriveFromDiskAcrossTheWholeLifecycle") { try $0.testStatesDeriveFromDiskAcrossTheWholeLifecycle() },
            .init(name: "testNoNetworkUnlessTheOperatorInitiates") { try $0.testNoNetworkUnlessTheOperatorInitiates() },
            .init(name: "testDownloadAuditIsContentFree") { try $0.testDownloadAuditIsContentFree() },
            .init(name: "testBadgesClaimOnlyEvalsThatExist") { try $0.testBadgesClaimOnlyEvalsThatExist() },
            .init(name: "testVRAMGuidanceIsHonestAgainstRealAndSmallMachines") { try $0.testVRAMGuidanceIsHonestAgainstRealAndSmallMachines() },
            .init(name: "testModelManagerChromeAndPaneReadIt") { try $0.testModelManagerChromeAndPaneReadIt() },
        ])
}
