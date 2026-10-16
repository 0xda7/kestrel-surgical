// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 2.4 — the Model Manager's check-pinned catalog. The catalog is
// STATIC SWIFT DATA, not a live scrape: every entry's files are pinned to
// an exact upstream revision and an exact SHA-256 per file, the same
// doctrine the NER artifact has followed since ADR-004 (docs/OPERATOR-
// MANUAL.md §7). Nothing in this file touches the network; nothing ever
// loads or executes a model — this mission manages ARTIFACTS only
// (inference wiring is mission 2.3+).
//
// ADR-003 boundary: every entry is a GENERIC artifact any
// OpenAI-compatible server (llama-box, vLLM, LM Studio, an ONNX runtime)
// can serve or consume. No entry names, depends on, or special-cases the
// Kestrel engine — the engine is a protocol peer, never a dependency.
//
// GATE HONESTY: each entry carries a G-gate badge sourced from the
// pinned eval facts in STATUS.md (2026-10-16). A badge may claim ONLY a
// status an eval actually produced. Today that means exactly two
// statuses exist — `notEvaluated` (no eval of any kind has been run for
// the entry) and `notYetPrimary` (an eval ran, tied or did not beat the
// deterministic floor, so the floor stays primary). No `.passed`, no
// `.primary`: the day a model beats a gate on a real corpus, that case
// is ADDED deliberately with its eval numbers, never silently.

// MARK: - Gate badges (truthful by construction)

/// The badge statuses that can honestly exist today. Deliberately closed:
/// there is no case that claims a model passed a gate or became primary,
/// because no model has (STATUS.md: the shipped NER engine holds recall
/// 1.000 on the current corpus — a tie — and the G2-hard corpus is
/// pending; no instruct model has been evaluated at all).
public enum ModelGateBadgeStatus: String, CaseIterable, Sendable {
    /// No G-gate eval has been run for this entry. The badge claims
    /// nothing.
    case notEvaluated
    /// An eval ran and the model did NOT take the primary path from the
    /// deterministic floor (tied, or the deciding corpus is still
    /// pending).
    case notYetPrimary
}

/// One entry's G-gate badge: the gate it answers to, the honest status,
/// and the one-line evidence naming the real eval fact the status rests
/// on. English core vocabulary, check-pinned, rendered verbatim as data
/// (the engine-refusal doctrine): the badge is a claim about eval state,
/// not chrome.
public struct ModelGateBadge: Sendable, Equatable {
    /// The gate this badge answers to ("G2"), or "—" when no gate's
    /// eval applies to the entry yet.
    public let gate: String
    public let status: ModelGateBadgeStatus
    /// The short label shown beside the entry ("not yet primary").
    public let label: String
    /// The evidence line: names the real STATUS.md fact(s).
    public let evidence: String

    public init(gate: String, status: ModelGateBadgeStatus, label: String, evidence: String) {
        self.gate = gate
        self.status = status
        self.label = label
        self.evidence = evidence
    }
}

// MARK: - Catalog entries

/// What an entry's artifact IS — honest guidance depends on the kind:
/// an instruct LLM serves a local OpenAI-compatible endpoint (the CPU/
/// GPU and RAM questions are real for it); the NER classifier runs in
/// this product's own process behind the rules floor (ADR-004).
public enum ModelArtifactKind: String, Sendable, Equatable {
    /// A GGUF instruct model an operator's local OpenAI-compatible
    /// server serves on the loopback endpoint.
    case instructLLM
    /// The ONNX token-classification NER artifact (MedKitNER's,
    /// hash-pinned since ADR-004).
    case nerClassifier
}

/// One file of an entry's artifact, pinned exactly: name, byte size,
/// lowercase-hex SHA-256, and the revision-pinned source URL.
public struct ModelCatalogFile: Sendable, Equatable {
    public let name: String
    public let byteCount: Int
    public let sha256: String
    public let sourceURL: URL

    public init(name: String, byteCount: Int, sha256: String, sourceURL: URL) {
        self.name = name
        self.byteCount = byteCount
        self.sha256 = sha256
        self.sourceURL = sourceURL
    }
}

/// One curated catalog entry. Check-pinned data: the fields are the
/// whole honest story an operator needs BEFORE choosing to download —
/// including the gate badge that may not flatter the model.
public struct ModelCatalogEntry: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let kind: ModelArtifactKind
    /// e.g. "Q4_K_M" or "fp32 ONNX".
    public let quantization: String
    /// Parameter count in millions (3200 = 3.2B), 66 = 66M.
    public let parameterCountMillions: Int
    /// Context window in tokens; nil when the artifact is not a
    /// generator (the NER classifier has no context-window claim).
    public let contextWindowTokens: Int?
    /// The honest RAM working-set estimate (bytes): file bytes plus the
    /// serving/inference overhead the guidance below reasons from.
    public let estimatedRAMBytes: Int
    public let license: String
    public let files: [ModelCatalogFile]
    public let badge: ModelGateBadge

    public init(id: String,
                name: String,
                kind: ModelArtifactKind,
                quantization: String,
                parameterCountMillions: Int,
                contextWindowTokens: Int?,
                estimatedRAMBytes: Int,
                license: String,
                files: [ModelCatalogFile],
                badge: ModelGateBadge) {
        self.id = id
        self.name = name
        self.kind = kind
        self.quantization = quantization
        self.parameterCountMillions = parameterCountMillions
        self.contextWindowTokens = contextWindowTokens
        self.estimatedRAMBytes = estimatedRAMBytes
        self.license = license
        self.files = files
        self.badge = badge
    }

    /// Total on-disk bytes across the artifact's files.
    public var totalByteCount: Int { files.reduce(0) { $0 + $1.byteCount } }
}

/// The check-pinned local catalog. Small instruct/medical models
/// realistic on practice hardware (3–8B class) plus the existing OpenMed
/// NER artifact. Every URL pins an exact upstream revision (a 40-hex
// commit) so a digest can never float; every digest below was fetched
/// and verified against the pinned revision on 2026-10-16.
public enum ModelCatalog {

    /// The pinned entries, in display order (NER first: it is the one
    /// artifact with a real eval history).
    public static let pinned: [ModelCatalogEntry] = [nerEntry, llama32Entry, qwen25Entry, llama31Entry, biomistralEntry]

    /// Entry lookup by id, the view's and store's currency.
    public static func entry(id: String) -> ModelCatalogEntry? {
        pinned.first { $0.id == id }
    }

    /// RAM working-set overhead folded into `estimatedRAMBytes`.
    /// Instruct LLM serving carries runtime + KV-cache headroom; the
    /// small ONNX classifier carries its runtime only.
    private static let llmOverheadBytes = 1_073_741_824        // 1 GiB
    private static let classifierOverheadBytes = 536_870_912   // 512 MiB

    private static func estimate(fileBytes: Int, kind: ModelArtifactKind) -> Int {
        fileBytes + (kind == .instructLLM ? llmOverheadBytes : classifierOverheadBytes)
    }

    // MARK: The NER artifact (ADR-004's, now cataloged)

    /// OpenMed's small PII token-classification artifact — the exact
    /// files docs/OPERATOR-MANUAL.md §7 fetches and NERModelChecks pins
    /// (model.onnx, tokenizer.json, id2label.json digests are identical
    /// here and there; the check gate pins the correspondence). Its
    /// badge is the mission's example: G2 ran, TIED the rule engine on
    /// the current corpus, the G2-hard corpus is pending — so it is NOT
    /// primary and says so.
    private static let nerEntry = ModelCatalogEntry(
        id: "openmed-pii-liteclinical-small-66m",
        name: "OpenMed PII LiteClinical Small 66M",
        kind: .nerClassifier,
        quantization: "fp32 ONNX",
        parameterCountMillions: 66,
        contextWindowTokens: nil,
        estimatedRAMBytes: estimate(fileBytes: 265_915_641 + 711_661 + 2_598 + 6_304 + 506, kind: .nerClassifier),
        license: "Apache-2.0",
        files: [
            ModelCatalogFile(
                name: "model.onnx",
                byteCount: 265_915_641,
                sha256: "09d2eee113d30e44e8b4d8b43f53d3d93060002ea1331afd435086bf3ec81247",
                sourceURL: URL(string: "https://huggingface.co/OpenMed/OpenMed-PII-LiteClinical-Small-66M-v1-onnx-android/resolve/48d93765f074085182b2d5e51eeaff79144846d5/model.onnx")!),
            ModelCatalogFile(
                name: "tokenizer.json",
                byteCount: 711_661,
                sha256: "cb374d6bc042c22455946f4e09a89d29882a199dfaf8fb25be00dc8b8857a448",
                sourceURL: URL(string: "https://huggingface.co/OpenMed/OpenMed-PII-LiteClinical-Small-66M-v1-onnx-android/resolve/48d93765f074085182b2d5e51eeaff79144846d5/tokenizer.json")!),
            ModelCatalogFile(
                name: "id2label.json",
                byteCount: 2_598,
                sha256: "40f57c6fa3d84775c7d3cd58d6ef3c4736250261f08572cbbaef1290b577c898",
                sourceURL: URL(string: "https://huggingface.co/OpenMed/OpenMed-PII-LiteClinical-Small-66M-v1-onnx-android/resolve/48d93765f074085182b2d5e51eeaff79144846d5/id2label.json")!),
            ModelCatalogFile(
                name: "config.json",
                byteCount: 6_304,
                sha256: "b43447138f6eb9dc37a24a55b6c59631141ca406dd05b57ef894e604b321a2b5",
                sourceURL: URL(string: "https://huggingface.co/OpenMed/OpenMed-PII-LiteClinical-Small-66M-v1-onnx-android/resolve/48d93765f074085182b2d5e51eeaff79144846d5/config.json")!),
            ModelCatalogFile(
                name: "tokenizer_config.json",
                byteCount: 506,
                sha256: "aea37102d1ad64100153428ff991ded3575c0f11f4fd889691eff2496b602972",
                sourceURL: URL(string: "https://huggingface.co/OpenMed/OpenMed-PII-LiteClinical-Small-66M-v1-onnx-android/resolve/48d93765f074085182b2d5e51eeaff79144846d5/tokenizer_config.json")!),
        ],
        badge: ModelGateBadge(
            gate: "G2",
            status: .notYetPrimary,
            label: "not yet primary",
            evidence: "G2 de-ID corpus: shipped rule engine recall 1.000, augmented 1.000 — a tie, nothing beaten; the deciding G2-hard corpus is pending, so the rules floor stays the primary path (STATUS.md, 2026-10-15)."))

    // MARK: Instruct LLMs (generic OpenAI-compatible-server artifacts)

    private static let llama32Entry = ModelCatalogEntry(
        id: "llama-3.2-3b-instruct-q4km",
        name: "Llama 3.2 3B Instruct",
        kind: .instructLLM,
        quantization: "Q4_K_M GGUF",
        parameterCountMillions: 3_200,
        contextWindowTokens: 131_072,
        estimatedRAMBytes: estimate(fileBytes: 2_019_377_696, kind: .instructLLM),
        license: "Llama 3.2 Community License",
        files: [
            ModelCatalogFile(
                name: "Llama-3.2-3B-Instruct-Q4_K_M.gguf",
                byteCount: 2_019_377_696,
                sha256: "6c1a2b41161032677be168d354123594c0e6e67d2b9227c84f296ad037c728ff",
                sourceURL: URL(string: "https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/5ab33fa94d1d04e903623ae72c95d1696f09f9e8/Llama-3.2-3B-Instruct-Q4_K_M.gguf")!),
        ],
        badge: instructBadge)

    private static let qwen25Entry = ModelCatalogEntry(
        id: "qwen2.5-7b-instruct-q4km",
        name: "Qwen2.5 7B Instruct",
        kind: .instructLLM,
        quantization: "Q4_K_M GGUF",
        parameterCountMillions: 7_600,
        contextWindowTokens: 32_768,
        estimatedRAMBytes: estimate(fileBytes: 3_993_201_344 + 689_872_288, kind: .instructLLM),
        license: "Apache-2.0",
        files: [
            ModelCatalogFile(
                name: "qwen2.5-7b-instruct-q4_k_m-00001-of-00002.gguf",
                byteCount: 3_993_201_344,
                sha256: "dfce12e3862a5283ccfb88221b48480e58745165de856439950d0f22590580db",
                sourceURL: URL(string: "https://huggingface.co/Qwen/Qwen2.5-7B-Instruct-GGUF/resolve/bb5d59e06d9551d752d08b292a50eb208b07ab1f/qwen2.5-7b-instruct-q4_k_m-00001-of-00002.gguf")!),
            ModelCatalogFile(
                name: "qwen2.5-7b-instruct-q4_k_m-00002-of-00002.gguf",
                byteCount: 689_872_288,
                sha256: "539cf93f78e887edea1c04e2d7d8cdaca9d01dae9c9025bcb8accbe29df3d72a",
                sourceURL: URL(string: "https://huggingface.co/Qwen/Qwen2.5-7B-Instruct-GGUF/resolve/bb5d59e06d9551d752d08b292a50eb208b07ab1f/qwen2.5-7b-instruct-q4_k_m-00002-of-00002.gguf")!),
        ],
        badge: instructBadge)

    private static let llama31Entry = ModelCatalogEntry(
        id: "meta-llama-3.1-8b-instruct-q4km",
        name: "Llama 3.1 8B Instruct",
        kind: .instructLLM,
        quantization: "Q4_K_M GGUF",
        parameterCountMillions: 8_000,
        contextWindowTokens: 131_072,
        estimatedRAMBytes: estimate(fileBytes: 4_920_739_232, kind: .instructLLM),
        license: "Llama 3.1 Community License",
        files: [
            ModelCatalogFile(
                name: "Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf",
                byteCount: 4_920_739_232,
                sha256: "7b064f5842bf9532c91456deda288a1b672397a54fa729aa665952863033557c",
                sourceURL: URL(string: "https://huggingface.co/bartowski/Meta-Llama-3.1-8B-Instruct-GGUF/resolve/bf5b95e96dac0462e2a09145ec66cae9a3f12067/Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf")!),
        ],
        badge: instructBadge)

    private static let biomistralEntry = ModelCatalogEntry(
        id: "biomistral-7b-q4km",
        name: "BioMistral 7B (medical)",
        kind: .instructLLM,
        quantization: "Q4_K_M GGUF",
        parameterCountMillions: 7_100,
        contextWindowTokens: 32_768,
        estimatedRAMBytes: estimate(fileBytes: 4_368_439_424, kind: .instructLLM),
        license: "Apache-2.0",
        files: [
            ModelCatalogFile(
                name: "BioMistral-7B.Q4_K_M.gguf",
                byteCount: 4_368_439_424,
                sha256: "3a73107045dfe7e3f113b392b0a67e3e6ca9fa9dae2abe301424ce5abd1721a6",
                sourceURL: URL(string: "https://huggingface.co/MaziyarPanahi/BioMistral-7B-GGUF/resolve/ae4f07544f1015dc8f5bf382b7582852638cbecf/BioMistral-7B.Q4_K_M.gguf")!),
        ],
        badge: instructBadge)

    /// The badge every instruct entry wears today, because it is the
    /// truth: no G-gate eval has been run for any of them. G1/G4 are
    /// evals of the product's deterministic components; G5 gates the
    /// quarantine mechanics around model OUTPUT, not catalog models.
    private static let instructBadge = ModelGateBadge(
        gate: "—",
        status: .notEvaluated,
        label: "not evaluated",
        evidence: "No G-gate eval exists for this model: G1/G4 measure the deterministic components, and G5 gates suggestion quarantine, not catalog entries. It is an artifact choice for a local OpenAI-compatible server — no eval has been run, so no eval is claimed.")
}
