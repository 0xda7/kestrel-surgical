// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>

import CryptoKit
import Foundation

// Mission 2.4 — the artifact half of the Model Manager. This store owns
// the artifact lifecycle (absent → downloading → verifying →
// verified-ready, with corrupt-refused as the loud exit), the
// operator-initiated verified download, and the content-free audit
// trail every attempt commits. It manages FILES ONLY: nothing here
// loads, parses, or executes a model (inference wiring is mission 2.3+),
// and downloads fetch MODEL ARTIFACTS only — there is no code path that
// uploads or transmits anything, and no telemetry of any kind.
//
// Doctrine encoded here:
// - OPERATOR-INITIATED ONLY. Constructing the store, reading states,
//   and refreshing the catalog perform ZERO network activity; the only
//   network this type can ever perform hides behind the one explicit
//   `download` entry point.
// - REFUSE, DON'T GUESS. A file whose SHA-256 does not match its pin is
//   refused with a sentence and discarded — never "repaired", never
//   installed, never silent.
// - PARTIAL/CORRUPT NEVER APPEAR INSTALLED. Staging files live beside
//   the destination under a `.partial` name the state machine treats as
//   "downloading", and installation is an atomic rename AFTER the full
//   digest verifies. A crash at any point leaves either "downloading"
//   (restartable: the stale partial is discarded and re-fetched) or
//   "absent" — never a half-installed artifact posing as ready.
// - EVERY ATTEMPT IS AUDITED, CONTENT-FREE (mission 2.2's discipline):
//   one `modelDownload` entry per file attempt — entry id, file name,
//   host, byte count, the received digest, the outcome. Never the URL
//   (query strings can carry tokens), never file content. An attempt
//   whose audit entry cannot commit is REPORTED AS REFUSED, never as
//   success.

// MARK: - Lifecycle

/// An entry's artifact state. `state(of:)` derives everything except
/// `.verifying` from the filesystem alone, so the gate can pin the
/// whole lifecycle deterministically; `.verifying` is the live phase
/// the download flow reports while a fetched file's digest is being
/// computed (between "bytes landed" and "digest proved").
public enum ModelArtifactState: Equatable, Sendable {
    /// No artifact files present.
    case absent
    /// A staged `.partial` exists (or some but not all files are
    /// installed) — an install in flight or interrupted; cleanly
    /// restartable via `download`.
    case downloading
    /// A fetched file's digest is being verified right now (live phase
    /// only — never derived from disk).
    case verifying
    /// Every file present and every pinned SHA-256 matches.
    case verifiedReady
    /// A file is present but does NOT match its pin — refused with the
    /// sentence. Corrupt artifacts never count as installed.
    case corruptRefused(String)
}

/// The live phases a download reports, so the surface can show
/// downloading and verifying honestly while they happen.
public enum ModelArtifactPhase: Equatable, Sendable {
    case downloading(file: String)
    case verifying(file: String)
}

// MARK: - Errors

/// Every way an operator-initiated download can end, each with its own
/// honest sentence. Core vocabulary: English like the engine's
/// refusals, check-pinned, rendered verbatim by callers.
public enum ModelArtifactError: Error, Equatable, Sendable {
    /// The fetched bytes do not match the pinned digest. The refusal
    /// sentence; nothing was installed.
    case corruptRefused(String)
    /// The transfer itself failed — connection refused, timeout, or a
    /// non-2xx answer. The sentence names which.
    case networkFailed(String)
    /// The attempt could not be recorded in the audit trail. An
    /// unaudited download is reported as refused, never as success.
    case auditRefused(String)

    /// The honest sentence for this outcome.
    public var sentence: String {
        switch self {
        case .corruptRefused(let s), .networkFailed(let s), .auditRefused(let s):
            return s
        }
    }
}

// MARK: - The store

/// The artifact store: state derivation, verified download, atomic
/// install, and the content-free audit — against injectable directories
/// so the check gate drills real files without touching the operator's.
public struct ModelArtifactStore {

    /// Per-file transfer bounds. Generous by design: real artifacts are
    /// multi-gigabyte and practice links are slow; a fixture in the
    /// checks can pin a tighter one.
    public struct Configuration: Sendable, Equatable {
        public var downloadTimeout: TimeInterval

        public static let standard = Configuration(downloadTimeout: 14_400)

        public init(downloadTimeout: TimeInterval = 14_400) {
            self.downloadTimeout = downloadTimeout
        }
    }

    /// The install root; each entry gets `<root>/<entry-id>/`.
    public let directory: URL
    /// The catalog the store resolves (the app passes the pinned
    /// catalog; checks pass fixtures pointed at their own mock server).
    public let catalog: [ModelCatalogEntry]
    /// Every download attempt commits here. Required — an unaudited
    /// download does not happen.
    public let audit: AuditLogStore
    public let now: () -> Date
    public let configuration: Configuration

    /// - Parameters:
    ///   - catalog: entries this store manages (default: the pinned
    ///     catalog).
    ///   - directory: install root (default: Application Support,
    ///     per-user, inside the product's own folder — the exact path
    ///     the pane documents for operator-managed placement).
    ///   - audit: the store every attempt commits its content-free
    ///     `modelDownload` entry to (default: the product's audit
    ///     store).
    ///   - now: caller-supplied clock for audit instants.
    public init(catalog: [ModelCatalogEntry] = ModelCatalog.pinned,
                directory: URL = ModelArtifactStore.defaultDirectory(),
                audit: AuditLogStore? = nil,
                now: @escaping () -> Date = { Date() },
                configuration: Configuration = .standard) {
        self.catalog = catalog
        self.directory = directory
        self.audit = audit ?? AuditLogStore(directory: AuditLogStore.defaultDirectory())
        self.now = now
        self.configuration = configuration
    }

    /// The product's default install root: Application Support,
    /// per-user, inside the product's own folder (the AuditLogStore
    /// convention).
    public static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("Kestrel Surgical", isDirectory: true)
            .appendingPathComponent("models", isDirectory: true)
    }

    /// The entry's install directory — the path the surface documents
    /// for operator-managed placement: place verified files here by
    /// hand and `state(of:)` judges them by their digests alone.
    public func installDirectory(of entry: ModelCatalogEntry) -> URL {
        directory.appendingPathComponent(entry.id, isDirectory: true)
    }

    // MARK: State (derived from the filesystem, no network ever)

    /// The entry's lifecycle state, judged from disk alone. Creating
    /// this store and calling this function performs ZERO network
    /// activity — pinned by check.
    public func state(of entry: ModelCatalogEntry) -> ModelArtifactState {
        let dir = installDirectory(of: entry)
        let files = FileManager.default
        var matching = 0
        for file in entry.files {
            let final = dir.appendingPathComponent(file.name)
            guard files.fileExists(atPath: final.path) else { continue }
            let received = Self.sha256(fileAt: final)
            guard received == file.sha256 else {
                return .corruptRefused(Self.corruptSentence(entry: entry, file: file, receivedSHA: received))
            }
            matching += 1
        }
        if matching == entry.files.count { return .verifiedReady }
        let partialExists = entry.files.contains {
            files.fileExists(atPath: dir.appendingPathComponent($0.name + Self.partialSuffix).path)
        }
        if matching > 0 || partialExists { return .downloading }
        return .absent
    }

    // MARK: The operator-initiated download (the ONLY network path)

    /// Download and verify every file of `entry`, installing each only
    /// after its full SHA-256 matches the pin. Operator-initiated by
    /// contract: nothing else in this type opens a socket. Each file
    /// attempt commits one content-free `modelDownload` audit entry;
    /// an attempt that cannot be audited is reported as refused.
    public func download(_ entry: ModelCatalogEntry,
                         progress: ((ModelArtifactPhase) -> Void)? = nil) async -> Result<ModelArtifactState, ModelArtifactError> {
        let dir = installDirectory(of: entry)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return .failure(.networkFailed(
                "The install directory could not be created at \(dir.path) — nothing was downloaded. This is a local disk problem; report it."))
        }

        let session = Self.makeSession()
        defer { session.finishTasksAndInvalidate() }

        for file in entry.files {
            switch await fetch(file: file, of: entry, into: dir, session: session, progress: progress) {
            case .success:
                continue
            case .failure(let error):
                return .failure(error)
            }
        }
        return .success(state(of: entry))
    }

    /// One file: fetch → stage → verify → atomic install → audit.
    private func fetch(file: ModelCatalogFile,
                       of entry: ModelCatalogEntry,
                       into dir: URL,
                       session: URLSession,
                       progress: ((ModelArtifactPhase) -> Void)?) async -> Result<Void, ModelArtifactError> {
        progress?(.downloading(file: file.name))
        var request = URLRequest(url: file.sourceURL)
        request.httpMethod = "GET"
        request.timeoutInterval = configuration.downloadTimeout

        let staged = dir.appendingPathComponent(file.name + Self.partialSuffix)
        let final = dir.appendingPathComponent(file.name)

        // 1 — Fetch to a URLSession temp file (large artifacts stream to
        //     disk, never into memory), then move it under our own
        //     staging name beside the destination.
        let temporary: URL
        do {
            let (tempURL, response) = try await session.download(for: request)
            temporary = tempURL
            guard let http = response as? HTTPURLResponse else {
                return auditedFailure(entry, file, bytes: 0, sha: "-", outcome: "no-status",
                                      error: .networkFailed("The artifact host answered without an HTTP status — no file was downloaded."))
            }
            guard (200..<300).contains(http.statusCode) else {
                return auditedFailure(entry, file, bytes: 0, sha: "-", outcome: "http-\(http.statusCode)",
                                      error: .networkFailed("The artifact host answered HTTP \(http.statusCode) for '\(file.name)' — nothing was downloaded. Try again later; the pinned revision is immutable, so a retry is always safe."))
            }
        } catch {
            let code = (error as NSError).code
            let outcome = code == NSURLErrorTimedOut ? "timeout" : "connection-refused"
            let sentence = code == NSURLErrorTimedOut
                ? "The download of '\(file.name)' did not finish within \(Int(configuration.downloadTimeout)) seconds — it was abandoned. Nothing was installed; a retry restarts it cleanly."
                : "The artifact host for '\(file.name)' could not be reached — no connection was made. Nothing was installed; check the network and retry."
            return auditedFailure(entry, file, bytes: 0, sha: "-", outcome: outcome,
                                  error: .networkFailed(sentence))
        }
        do {
            try? FileManager.default.removeItem(at: staged)
            try FileManager.default.moveItem(at: temporary, to: staged)
        } catch {
            return auditedFailure(entry, file, bytes: 0, sha: "-", outcome: "staging-failed",
                                  error: .networkFailed("The downloaded bytes for '\(file.name)' could not be staged at \(staged.path) — nothing was installed. This is a local disk problem; report it."))
        }

        // 2 — Verify the FULL digest of the staged bytes.
        progress?(.verifying(file: file.name))
        let receivedSHA = Self.sha256(fileAt: staged)
        let receivedBytes = (try? FileManager.default.attributesOfItem(atPath: staged.path))?[.size] as? Int ?? 0

        // 3 — Refuse, don't guess: a mismatched digest discards the
        //     staged copy and refuses with the sentence.
        guard receivedSHA == file.sha256 else {
            try? FileManager.default.removeItem(at: staged)
            return auditedFailure(entry, file, bytes: receivedBytes, sha: receivedSHA, outcome: "corrupt-refused",
                                  error: .corruptRefused(Self.corruptSentence(entry: entry, file: file, receivedSHA: receivedSHA)))
        }

        // 4 — Atomic install: rename within the directory. If a final
        //     file already exists it is replaced atomically; a crash
        //     before this point leaves only the staging file (state:
        //     downloading, cleanly restartable), never a corrupt
        //     artifact posing as installed.
        do {
            if FileManager.default.fileExists(atPath: final.path) {
                _ = try FileManager.default.replaceItemAt(final, withItemAt: staged)
            } else {
                try FileManager.default.moveItem(at: staged, to: final)
            }
        } catch {
            try? FileManager.default.removeItem(at: staged)
            return auditedFailure(entry, file, bytes: receivedBytes, sha: receivedSHA, outcome: "install-failed",
                                  error: .networkFailed("The verified file '\(file.name)' could not be moved into place at \(final.path) — nothing was installed. This is a local disk problem; report it."))
        }

        // 5 — Audited success: the file is verified and installed.
        return audited(entry, file, bytes: receivedBytes, sha: receivedSHA, outcome: "installed")
    }

    // MARK: Audit (content-free, every attempt)

    /// Commit one content-free `modelDownload` entry: entry id, file
    /// name, HOST ONLY (never the URL — query strings can carry
    /// tokens), received byte count, received digest, outcome.
    private func audited(_ entry: ModelCatalogEntry,
                         _ file: ModelCatalogFile,
                         bytes: Int, sha: String, outcome: String) -> Result<Void, ModelArtifactError> {
        let detail = "entry=\(entry.id);file=\(file.name);host=\(Self.host(of: file.sourceURL));bytes=\(bytes);sha256=\(sha);outcome=\(outcome)"
        do {
            try audit.append(kind: .modelDownload, timestamp: now(), detail: detail)
        } catch {
            return .failure(.auditRefused(
                "The download of '\(file.name)' could not be recorded in the audit trail (\(error)) — an unaudited download is reported as refused, not as success."))
        }
        return .success(())
    }

    /// An audited failure: the attempt's outcome is recorded first (a
    /// refusal is still an event worth auditing), then the failure is
    /// returned — unless even the audit refuses, which outranks it.
    private func auditedFailure(_ entry: ModelCatalogEntry,
                                _ file: ModelCatalogFile,
                                bytes: Int, sha: String, outcome: String,
                                error: ModelArtifactError) -> Result<Void, ModelArtifactError> {
        let audited = audited(entry, file, bytes: bytes, sha: sha, outcome: outcome)
        if case .failure = audited { return audited }
        return .failure(error)
    }

    /// The host of a pinned source URL, for the audit trail only —
    /// never its path or query. Unparseable input reads back as "-",
    /// never a guess.
    static func host(of url: URL) -> String {
        guard let host = url.host, !host.isEmpty else { return "-" }
        return host
    }

    // MARK: The refusal sentence (check-pinned)

    /// The corrupt-artifact refusal: names the file, both digests, the
    /// discard, and the manual-placement path — the exact facts an
    /// operator needs, never a "repair".
    static func corruptSentence(entry: ModelCatalogEntry, file: ModelCatalogFile, receivedSHA: String) -> String {
        "The artifact was refused: '\(file.name)' for '\(entry.name)' does not match its pinned SHA-256 (expected \(file.sha256), received \(receivedSHA)). Nothing was installed and the corrupt copy was discarded. Re-download it, or place a verified copy manually in \(entry.id)/."
    }

    // MARK: Session (no proxy, no scheme downgrade)

    /// The only session downloads speak through:
    /// - `connectionProxyDictionary` emptied — a system proxy is a
    ///   network path around the pinned host;
    /// - redirects followed ONLY when they stay on https, or keep the
    ///   same non-https scheme (loopback fixtures) — never a scheme
    ///   downgrade. Real artifact hosts redirect within https (the
    ///   pinned `resolve` URL to the CDN that holds the bytes), so a
    ///   no-redirect policy would make every real download fail while
    ///   pretending to be stricter.
    private static func makeSession() -> URLSession {
        final class NoDowngradeRedirects: NSObject, URLSessionTaskDelegate {
            func urlSession(_ session: URLSession,
                            task: URLSessionTask,
                            willPerformHTTPRedirection response: HTTPURLResponse,
                            newRequest request: URLRequest,
                            completionHandler: @escaping (URLRequest?) -> Void) {
                let newScheme = request.url?.scheme?.lowercased()
                let originalScheme = task.originalRequest?.url?.scheme?.lowercased()
                if newScheme == "https" || (newScheme != nil && newScheme == originalScheme) {
                    completionHandler(request)
                } else {
                    completionHandler(nil)
                }
            }
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration,
                          delegate: NoDowngradeRedirects(),
                          delegateQueue: nil)
    }

    // MARK: Digests

    static let partialSuffix = ".partial"

    /// Streamed SHA-256 of a file's bytes — multi-gigabyte artifacts
    /// hash in constant memory. Lowercase hex, matching the catalog
    /// pins; an unreadable file reads as "-" (never a guess).
    static func sha256(fileAt url: URL) -> String {
        guard let stream = InputStream(url: url) else { return "-" }
        stream.open()
        defer { stream.close() }
        var hasher = SHA256()
        let chunkSize = 4 * 1_048_576
        var chunk = [UInt8](repeating: 0, count: chunkSize)
        while stream.hasBytesAvailable {
            let read = stream.read(&chunk, maxLength: chunkSize)
            if read < 0 { return "-" }
            if read == 0 { break }
            hasher.update(data: chunk[0..<read])
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
