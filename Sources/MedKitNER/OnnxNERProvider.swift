// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: Apache-2.0

// MedKit-bound neural NER, v1: OpenMed's ONNX token-classification artifact
// (OpenMed-PII-LiteClinical-Small-66M-v1, DistilBERT, fp32, opset 18) run
// through ONNX Runtime's C API on the CPU execution provider, behind
// SurgeonKit's NERProvider seam. This module is the ONLY product code that
// touches ONNX Runtime; the deterministic core never calls a model
// (docs/inference-plan.md §1) — a provider AUGMENTS the rules and the rules
// floor always wins (NERProvider.swift).
//
// Doctrine encoded here:
// - THE ARTIFACT IS OPERATOR-OWNED, NEVER VENDORED. The model, tokenizer,
//   and label map live outside the repository (see OPERATOR-MANUAL §7 for
//   the fetch recipe and pinned hashes); a missing artifact is a thrown
//   error naming the exact expected path, never a fallback or a guess.
// - REFUSE RATHER THAN GUESS. A session whose inputs/outputs are not the
//   documented token-classification contract (input_ids + attention_mask →
//   logits), an id2label that is not a dense BIO map, or a tokenizer.json
//   this tokenizer does not reproduce — all refuse at load, loudly.
// - LOCAL ONLY. CPU execution provider, two intra-op threads (the operator
//   resource ceiling), no network, and ORT logging kept at warning level so
//   nothing about note text is ever logged.
// - HOSTILE OUTPUT CANNOT PANIC THE SEAM. Spans are built from tokenizer
//   ranges over the original string (scalar-aligned by construction) and
//   finite confidences; the seam re-validates everything anyway
//   (NERProvider.swift: hostile model output is data, not trust).
//
// Swift language mode 6 / strict concurrency: the class is immutable after
// init and marked @unchecked Sendable only because the C API surface is
// pointers; ONNX Runtime documents OrtSession Run as thread-safe, and every
// stored pointer is released exactly once in deinit.

import CONNXRuntime
import Foundation
import SurgeonKit

/// Errors loading or running the ONNX NER provider. Every case carries the
/// exact fact needed to fix it — a missing artifact names the path and the
/// manual section with the fetch recipe.
public enum OnnxNERError: Error, CustomStringConvertible {
    case artifactMissing(path: String, files: [String])
    case tokenizer(String)
    case malformed(String)
    case contractViolation(String)
    case ort(String)

    public var description: String {
        switch self {
        case .artifactMissing(let path, let files):
            "ONNX NER artifact incomplete at \(path): missing \(files.joined(separator: ", ")). "
                + "Fetch it per OPERATOR-MANUAL §7 (curl from OpenMed's onnx-android export; "
                + "the hashes are pinned in surgeon-checks)."
        case .tokenizer(let detail):
            "ONNX NER tokenizer failed to load: \(detail)"
        case .malformed(let detail):
            "ONNX NER artifact malformed: \(detail)"
        case .contractViolation(let detail):
            "ONNX NER model does not match the token-classification contract: \(detail)"
        case .ort(let detail):
            "ONNX Runtime error: \(detail)"
        }
    }
}

/// The v1 neural PII provider: OpenMed's small PII model behind the
/// `NERProvider` seam.
///
/// Construct with the artifact directory (default: the operator's models
/// area, outside the repo). `findPII` returns model-proposed spans in the
/// seam's coordinate system (UTF-8 byte offsets); the merge doctrine —
/// rules win every overlap, low confidence routes to humans — is enforced
/// by the seam, not here.
public final class OnnxNERProvider: NERProvider, @unchecked Sendable {
    public let name = "openmed-pii-liteclinical-small-66m-v1-onnx-fp32"

    /// The operator-owned artifact location (never inside the repo).
    public static let defaultModelDirectory = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent("KimiK3_Nvidia/models/OpenMed-PII-LiteClinical-Small-66M-v1-onnx-android")

    /// Files the artifact must carry, with the roles they play.
    public static let requiredFiles = ["model.onnx", "tokenizer.json", "id2label.json"]

    private let tokenizer: BertWordPieceTokenizer
    private let labels: [String]
    private let api: OrtApi
    private let session: OpaquePointer
    private let sessionOptions: OpaquePointer
    private let environment: OpaquePointer
    private let memoryInfo: OpaquePointer

    // MARK: - Loading

    /// Loads the artifact at `directory` (nil = `defaultModelDirectory`)
    /// and creates the ONNX Runtime session. Throws `OnnxNERError` on any
    /// missing file, malformed metadata, contract violation, or ORT
    /// failure.
    public init(directory: URL? = nil) throws {
        let dir = directory ?? Self.defaultModelDirectory
        let paths = Self.requiredFiles.map { dir.appendingPathComponent($0) }
        let missing = paths.filter { !FileManager.default.fileExists(atPath: $0.path) }
        guard missing.isEmpty else {
            throw OnnxNERError.artifactMissing(path: dir.path, files: missing.map(\.lastPathComponent))
        }

        guard let tokenizer = try? BertWordPieceTokenizer(tokenizerJSON: paths[1])
        else { throw OnnxNERError.tokenizer("tokenizer.json rejected (configuration not reproduced)") }
        self.tokenizer = tokenizer

        guard let id2labelData = try? Data(contentsOf: paths[2]),
              let idMap = try? JSONSerialization.jsonObject(with: id2labelData) as? [String: String]
        else { throw OnnxNERError.malformed("id2label.json unreadable") }
        var labels = [String](repeating: "O", count: idMap.count)
        for (key, value) in idMap {
            guard let index = Int(key), index >= 0, index < labels.count else {
                throw OnnxNERError.malformed("id2label key '\(key)' out of range")
            }
            labels[index] = value
        }
        guard labels.allSatisfy({ !$0.isEmpty }) else {
            throw OnnxNERError.malformed("id2label.json is not a dense map")
        }
        guard labels.first == "O" else {
            throw OnnxNERError.contractViolation("label 0 is '\(labels.first ?? "")', expected O")
        }
        self.labels = labels

        // ONNX Runtime session (CPU execution provider, two threads — the
        // operator resource ceiling applies to inference too).
        let apiBase = OrtGetApiBase()
        guard let apiBase, let apiPointer = apiBase.pointee.GetApi(UInt32(ORT_API_VERSION)) else {
            throw OnnxNERError.ort("OrtGetApiBase/GetApi returned nil")
        }
        // The OrtApi struct (function pointers) is valid for the process
        // lifetime; holding the dereferenced value is the standard C API
        // usage pattern and what the smoke test exercised. Everything below
        // uses the LOCAL copy so no closure captures a half-initialized self.
        let api = apiPointer.pointee
        self.api = api

        var environment: OpaquePointer?
        try Self.check(api.CreateEnv(ORT_LOGGING_LEVEL_WARNING, "MedKitNER", &environment), api, "CreateEnv")
        guard let environment else { throw OnnxNERError.ort("CreateEnv produced nil") }
        self.environment = environment

        var sessionOptions: OpaquePointer?
        try Self.check(api.CreateSessionOptions(&sessionOptions), api, "CreateSessionOptions")
        guard let sessionOptions else { throw OnnxNERError.ort("CreateSessionOptions produced nil") }
        try Self.check(api.SetIntraOpNumThreads(sessionOptions, 2), api, "SetIntraOpNumThreads")
        try Self.check(api.SetSessionGraphOptimizationLevel(sessionOptions, ORT_ENABLE_ALL), api, "SetSessionGraphOptimizationLevel")
        self.sessionOptions = sessionOptions

        let modelPath = paths[0].path
        var session: OpaquePointer?
        try modelPath.withCString { cString in
            try Self.check(
                api.CreateSession(environment, cString, sessionOptions, &session),
                api, "CreateSession(\(modelPath))")
        }
        guard let session else { throw OnnxNERError.ort("CreateSession produced nil") }
        self.session = session

        var memoryInfo: OpaquePointer?
        try Self.check(api.CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memoryInfo), api, "CreateCpuMemoryInfo")
        guard let memoryInfo else { throw OnnxNERError.ort("CreateCpuMemoryInfo produced nil") }
        self.memoryInfo = memoryInfo

        // The artifact contract (openmed-onnx.json): input_ids +
        // attention_mask in, logits out. Anything else refuses.
        let inputNames = try Self.ioNames(api: api, session: session, isInput: true)
        let outputNames = try Self.ioNames(api: api, session: session, isInput: false)
        guard Set(inputNames) == ["input_ids", "attention_mask"], outputNames == ["logits"] else {
            throw OnnxNERError.contractViolation(
                "inputs \(inputNames), outputs \(outputNames)")
        }
    }

    deinit {
        api.ReleaseMemoryInfo(memoryInfo)
        api.ReleaseSession(session)
        api.ReleaseSessionOptions(sessionOptions)
        api.ReleaseEnv(environment)
    }

    // MARK: - NERProvider

    public func findPII(_ text: String) -> [NERSpan] {
        // Deterministic pipeline: tokenize → per-window logits → argmax →
        // consecutive-same-entity aggregation → seam spans. Any ORT failure
        // returns no spans (a model failing degrades capability, never
        // correctness — the rules floor is unaffected).
        let windows = tokenizer.encode(text)
        var tagged: [(range: Range<String.Index>, label: String, confidence: Double)] = []
        for window in windows {
            guard let logits = try? run(window) else { return [] }
            tagged.append(contentsOf: decode(window: window, logits: logits))
        }
        return spans(text: text, tagged: tagged)
    }

    // MARK: - Inference

    /// Runs one window; returns `[seq][labels]` logits.
    private func run(_ window: [WordPieceToken]) throws -> [[Float]] {
        var inputIDs = window.map { Int64($0.id) }
        var attentionMask = [Int64](repeating: 1, count: window.count)
        let sequenceLength = window.count

        let inputTensors: [OpaquePointer?] = try [
            inputIDs.withUnsafeMutableBufferPointer { buffer in
                try makeTensor(shape: [1, Int64(sequenceLength)], elements: buffer)
            },
            attentionMask.withUnsafeMutableBufferPointer { buffer in
                try makeTensor(shape: [1, Int64(sequenceLength)], elements: buffer)
            },
        ]
        defer { inputTensors.forEach { $0.map(api.ReleaseValue) } }

        let inputNames: [UnsafePointer<CChar>?] = ["input_ids", "attention_mask"].map { ($0 as NSString).utf8String }
        let outputNames: [UnsafePointer<CChar>?] = [("logits" as NSString).utf8String]
        var output: OpaquePointer?
        var outputArray: [OpaquePointer?] = []
        try inputNames.withUnsafeBufferPointer { names in
            try inputTensors.withUnsafeBufferPointer { values in
                try outputNames.withUnsafeBufferPointer { outNames in
                    try Self.check(
                        api.Run(session, nil, names.baseAddress, values.baseAddress, 2,
                                outNames.baseAddress, 1, &output),
                        api, "Run")
                }
            }
        }
        outputArray.append(output)
        defer { outputArray.compactMap { $0 }.forEach(api.ReleaseValue) }

        // Shape [1, seq, labels] → [[Float]].
        var info: OpaquePointer?
        try Self.check(api.GetTensorTypeAndShape(output, &info), api, "GetTensorTypeAndShape")
        defer { api.ReleaseTensorTypeAndShapeInfo(info) }
        var dimensionCount: Int = 0
        try Self.check(api.GetDimensionsCount(info, &dimensionCount), api, "GetDimensionsCount")
        var dimensions = [Int64](repeating: 0, count: dimensionCount)
        try dimensions.withUnsafeMutableBufferPointer { buffer in
            try Self.check(api.GetDimensions(info, buffer.baseAddress, buffer.count), api, "GetDimensions")
        }
        guard dimensionCount == 3,
              dimensions[0] == 1,
              dimensions[1] == Int64(sequenceLength),
              dimensions[2] == Int64(labels.count)
        else { throw OnnxNERError.contractViolation("logits shape \(dimensions)") }

        var data: UnsafeMutableRawPointer?
        try Self.check(api.GetTensorMutableData(output, &data), api, "GetTensorMutableData")
        let total = sequenceLength * labels.count
        let floats = data!.bindMemory(to: Float.self, capacity: total)
        return (0..<sequenceLength).map { token in
            Array(UnsafeBufferPointer(start: floats + token * labels.count, count: labels.count))
        }
    }

    /// Creates an int64 input tensor borrowing `elements` for the duration
    /// of the call (the caller keeps the arrays alive through Run).
    private func makeTensor(shape: [Int64], elements: UnsafeMutableBufferPointer<Int64>) throws -> OpaquePointer? {
        var tensor: OpaquePointer?
        var shape = shape
        try shape.withUnsafeMutableBufferPointer { shapeBuffer in
            try Self.check(
                api.CreateTensorWithDataAsOrtValue(
                    memoryInfo,
                    UnsafeMutableRawPointer(elements.baseAddress),
                    elements.count * MemoryLayout<Int64>.stride,
                    shapeBuffer.baseAddress, shapeBuffer.count,
                    ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &tensor),
                api, "CreateTensorWithDataAsOrtValue")
        }
        return tensor
    }

    /// Argmax + softmax confidence per non-special token of one window.
    /// Numerically stable softmax (subtract the row max); non-finite logit
    /// rows are skipped — hostile output is data, not trust.
    private func decode(window: [WordPieceToken], logits: [[Float]]) -> [(range: Range<String.Index>, label: String, confidence: Double)] {
        var out: [(Range<String.Index>, String, Double)] = []
        for (tokenIndex, token) in window.enumerated() where !token.isSpecial {
            guard let range = token.range, !logits[tokenIndex].isEmpty else { continue }
            let row = logits[tokenIndex]
            guard row.allSatisfy(\.isFinite) else { continue }
            let maxLogit = row.max() ?? 0
            let denominator = row.reduce(0.0) { $0 + exp(Double($1 - maxLogit)) }
            var best = 0
            var bestLogit = -Float.greatestFiniteMagnitude
            for (labelIndex, logit) in row.enumerated() where logit > bestLogit {
                bestLogit = logit
                best = labelIndex
            }
            let confidence = denominator > 0 ? exp(Double(row[best] - maxLogit)) / denominator : 0
            out.append((range, labels[best < labels.count ? best : 0], min(max(confidence, 0), 1)))
        }
        return out
    }

    /// Aggregates consecutive same-entity tokens into spans ("simple"
    /// aggregation: B-x / I-x of the same entity type merge; an I- without
    /// a B- starts its own span, exactly like HF's default). Span
    /// confidence is the WEAKEST member token — a chain is as trustworthy
    /// as its least confident link, and the seam routes < 0.5 to humans.
    private func spans(text: String, tagged: [(range: Range<String.Index>, label: String, confidence: Double)]) -> [NERSpan] {
        let utf8 = text.utf8
        var result: [NERSpan] = []
        var current: (entity: String, lower: String.Index, upper: String.Index, confidence: Double)?

        func flush() {
            guard let span = current else { return }
            result.append(
                NERSpan(
                    text: String(text[span.lower..<span.upper]),
                    kind: Self.deIDKind(forOpenMedLabel: span.entity),
                    lowerBound: utf8.distance(from: utf8.startIndex, to: span.lower),
                    upperBound: utf8.distance(from: utf8.startIndex, to: span.upper),
                    confidence: span.confidence))
            current = nil
        }

        for item in tagged {
            let entity = item.label.hasPrefix("B-") || item.label.hasPrefix("I-")
                ? String(item.label.dropFirst(2)) : ""
            if entity.isEmpty {
                flush()
                continue
            }
            if let span = current, span.entity == entity {
                current = (entity, span.lower, item.range.upperBound, min(span.confidence, item.confidence))
            } else {
                flush()
                current = (entity, item.range.lowerBound, item.range.upperBound, item.confidence)
            }
        }
        flush()
        return result
    }

    // MARK: - Label mapping

    /// Maps an OpenMed PII entity label onto the de-ID class vocabulary.
    ///
    /// The rules engine's classes are the ground vocabulary; model classes
    /// with a direct equivalent map onto it, and EVERYTHING ELSE — blood
    /// type, biometric identifiers, credentials — maps to a review
    /// candidate: fail-closed human sign-off, never silent scrubbing and
    /// never silent retention (the DNI-typo doctrine applied to models).
    public static func deIDKind(forOpenMedLabel label: String) -> DeIdKind {
        switch label {
        case "first_name", "last_name", "user_name": return .personName
        case "date", "date_of_birth", "date_time", "time": return .date
        case "ssn", "tax_id": return .ssn
        case "phone_number": return .phone
        case "fax_number": return .fax
        case "email": return .email
        case "ipv4", "ipv6": return .ip
        case "url": return .url
        case "medical_record_number": return .mrn
        case "account_number", "customer_id", "unique_id", "employee_id",
             "health_plan_beneficiary_number": return .patientID
        case "postcode": return .zip
        case "age": return .age
        case "street_address": return .streetAddress
        case "certificate_license_number": return .licenseNumber
        case "device_identifier", "vehicle_identifier", "license_plate",
             "mac_address": return .deviceSerial
        default: return .reviewCandidate
        }
    }

    // MARK: - C API helpers

    private static func check(_ status: OrtStatusPtr?, _ api: OrtApi, _ what: String) throws {
        guard let status else { return }
        let message = api.GetErrorMessage(status).map { String(cString: $0) } ?? "unknown status"
        api.ReleaseStatus(status)
        throw OnnxNERError.ort("\(what): \(message)")
    }

    private static func ioNames(api: OrtApi, session: OpaquePointer,
                                isInput: Bool) throws -> [String] {
        var count: Int = 0
        if isInput {
            try check(api.SessionGetInputCount(session, &count), api, "SessionGetInputCount")
        } else {
            try check(api.SessionGetOutputCount(session, &count), api, "SessionGetOutputCount")
        }
        var allocator: UnsafeMutablePointer<OrtAllocator>?
        try check(api.GetAllocatorWithDefaultOptions(&allocator), api, "GetAllocatorWithDefaultOptions")
        guard let allocator else { throw OnnxNERError.ort("default allocator is nil") }
        var names: [String] = []
        for index in 0..<count {
            var name: UnsafeMutablePointer<CChar>?
            if isInput {
                try check(api.SessionGetInputName(session, index, allocator, &name), api, "SessionGetInputName")
            } else {
                try check(api.SessionGetOutputName(session, index, allocator, &name), api, "SessionGetOutputName")
            }
            if let name { names.append(String(cString: name)) }
            _ = api.AllocatorFree(allocator, name)
        }
        return names
    }
}
