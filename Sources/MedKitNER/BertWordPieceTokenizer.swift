// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: Apache-2.0

// MedKit-bound neural NER support: a BertWordPiece tokenizer that reproduces
// the Hugging Face `tokenizer.json` shipped inside OpenMed's ONNX artifacts
// (BertNormalizer + BertPreTokenizer + WordPiece) while tracking, for every
// produced token, the exact span it came from in the ORIGINAL text — the
// coordinate system `NERSpan` demands. Foundation-only; staged for
// extraction into the standalone `kestrel-medkit` package with the rest of
// the de-ID pack.
//
// Doctrine encoded here:
// - REFUSE RATHER THAN GUESS. Loading a tokenizer.json whose normalizer,
//   pre-tokenizer, or model is anything other than the Bert/WordPiece
//   configuration this file implements is a thrown error, not a best-effort
//   approximation: token ids silently diverging from training would corrupt
//   every downstream label.
// - OFFSETS ARE GROUND TRUTH BY CONSTRUCTION. Every token's range is derived
//   from the original scalars it covers, so a token span can never land
//   mid-scalar or outside the input.
// - NO NETWORK, NO GLOBAL STATE. Construction is pure data-in data-out from
//   local files.

import Foundation

/// One produced token: its vocab id and the range of the ORIGINAL string it
/// covers. Special tokens ([CLS]/[SEP]) carry `nil` ranges.
public struct WordPieceToken: Sendable, Equatable {
    public let id: Int
    public let range: Range<String.Index>?
    /// True for [CLS]/[SEP] (added by the encoder, not from the text).
    public let isSpecial: Bool

    public init(id: Int, range: Range<String.Index>?, isSpecial: Bool) {
        self.id = id
        self.range = range
        self.isSpecial = isSpecial
    }
}

/// A BERT-family WordPiece tokenizer loaded from a `tokenizer.json`.
///
/// Implements exactly the pipeline OpenMed's DistilBERT artifacts specify:
/// BertNormalizer (clean text, CJK isolation, lowercase, NFD accent strip),
/// BertPreTokenizer (whitespace split + Unicode-punctuation isolation), and
/// greedy longest-match WordPiece with the `##` continuation prefix. Input
/// longer than the model's window is encoded as consecutive disjoint
/// windows — every token lands in exactly one window, in order.
public final class BertWordPieceTokenizer: Sendable {
    private let vocab: [String: Int]
    private let unkID: Int
    private let clsID: Int
    private let sepID: Int
    private let maxSequenceLength: Int
    /// HF WordPiece default: words longer than this become [UNK] whole.
    private let maxInputCharsPerWord = 100

    // MARK: - Loading

    public enum TokenizerError: Error, CustomStringConvertible {
        case unreadable(underlying: String)
        case malformed(String)
        case unsupported(String)

        public var description: String {
            switch self {
            case .unreadable(let underlying):
                "tokenizer.json unreadable: \(underlying)"
            case .malformed(let what):
                "tokenizer.json malformed: \(what)"
            case .unsupported(let what):
                "tokenizer.json unsupported by this tokenizer (refuse rather than guess): \(what)"
            }
        }
    }

    /// Loads and validates `tokenizer.json` at `url`.
    ///
    /// Throws `unsupported` when the file carries any normalizer,
    /// pre-tokenizer, or model type this implementation does not reproduce
    /// — a changed artifact must be a loud failure, never silent drift.
    public convenience init(tokenizerJSON url: URL) throws {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw TokenizerError.unreadable(underlying: error.localizedDescription) }
        let object: [String: Any]
        do {
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw TokenizerError.malformed("top level is not an object")
            }
            object = parsed
        } catch let error as TokenizerError { throw error }
        catch { throw TokenizerError.malformed(error.localizedDescription) }
        try self.init(object: object)
    }

    public init(object: [String: Any]) throws {
        guard let model = object["model"] as? [String: Any],
              (model["type"] as? String) == "WordPiece"
        else { throw TokenizerError.unsupported("model type is not WordPiece") }
        guard let vocabObject = model["vocab"] as? [String: Int], !vocabObject.isEmpty
        else { throw TokenizerError.malformed("model.vocab missing or empty") }

        // The normalizer must be exactly the Bert configuration implemented
        // below; anything else refuses.
        guard let normalizer = object["normalizer"] as? [String: Any],
              (normalizer["type"] as? String) == "BertNormalizer"
        else { throw TokenizerError.unsupported("normalizer is not BertNormalizer") }
        let cleanText = normalizer["clean_text"] as? Bool ?? true
        let handleChinese = normalizer["handle_chinese_chars"] as? Bool ?? true
        let lowercase = normalizer["lowercase"] as? Bool ?? false
        let stripAccents = normalizer["strip_accents"] as? Bool ?? lowercase
        guard cleanText, handleChinese, lowercase, stripAccents
        else { throw TokenizerError.unsupported("normalizer is not the lowercase+accent-strip Bert configuration") }

        guard let preTokenizer = object["pre_tokenizer"] as? [String: Any],
              (preTokenizer["type"] as? String) == "BertPreTokenizer"
        else { throw TokenizerError.unsupported("pre_tokenizer is not BertPreTokenizer") }

        guard let unk = model["unk_token"] as? String,
              let unkID = vocabObject[unk],
              let clsID = vocabObject["[CLS]"],
              let sepID = vocabObject["[SEP]"]
        else { throw TokenizerError.malformed("special tokens missing from vocab") }

        self.vocab = vocabObject
        self.unkID = unkID
        self.clsID = clsID
        self.sepID = sepID
        self.maxSequenceLength = 512
    }

    /// Test/check constructor: a fixed vocab under the same pipeline.
    public init(vocab: [String: Int]) {
        self.vocab = vocab
        self.unkID = vocab["[UNK]"] ?? 1
        self.clsID = vocab["[CLS]"] ?? 2
        self.sepID = vocab["[SEP]"] ?? 3
        self.maxSequenceLength = 512
    }

    // MARK: - Encoding

    /// Encodes `text` into windows of at most 512 tokens (content plus
    /// [CLS]/[SEP]), in text order; the concatenation of all windows'
    /// content tokens is the complete tokenization of the text.
    public func encode(_ text: String) -> [[WordPieceToken]] {
        let contentTokens = preTokenize(text, in: text.unicodeScalars).flatMap { wordPiece($0, in: text) }
        let windowContent = maxSequenceLength - 2
        var windows: [[WordPieceToken]] = []
        var index = 0
        while index < contentTokens.count {
            let end = min(index + windowContent, contentTokens.count)
            windows.append(
                [WordPieceToken(id: clsID, range: nil, isSpecial: true)]
                    + contentTokens[index..<end]
                    + [WordPieceToken(id: sepID, range: nil, isSpecial: true)])
            index = end
        }
        if windows.isEmpty {
            // Empty or whitespace-only text still produces one [CLS][SEP]
            // window so callers always have a valid batch member.
            windows.append([
                WordPieceToken(id: clsID, range: nil, isSpecial: true),
                WordPieceToken(id: sepID, range: nil, isSpecial: true)])
        }
        return windows
    }

    // MARK: - Pre-tokenization (BertPreTokenizer + CJK isolation)

    /// Splits the original text into pre-token ranges — maximal runs of
    /// word scalars; each punctuation and CJK scalar is its own pre-token
    /// (BertNormalizer's CJK handling surrounds those with spaces, which is
    /// the same split). Word scalars = not whitespace, not Unicode
    /// punctuation (category P*), not CJK; symbols (S*) stay in words,
    /// matching the fast tokenizer's `\p{P}` split. Ranges are scalar-view
    /// indices of the original string.
    private func preTokenize(_ text: String, in scalars: String.UnicodeScalarView) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var runStart: String.Index?
        var index = scalars.startIndex
        while index < scalars.endIndex {
            let scalar = scalars[index]
            let isPunctuation = Self.isPunctuation(scalar.properties.generalCategory)
            let isCJK = Self.isCJK(scalar)
            if scalar.properties.isWhitespace {
                if let start = runStart { ranges.append(start..<index); runStart = nil }
            } else if isPunctuation || isCJK {
                if let start = runStart { ranges.append(start..<index); runStart = nil }
                ranges.append(index..<scalars.index(after: index))
            } else if runStart == nil {
                runStart = index
            }
            index = scalars.index(after: index)
        }
        if let start = runStart { ranges.append(start..<scalars.endIndex) }
        return ranges
    }

    /// Unicode category P* — the set the fast tokenizer's `\p{P}` split
    /// isolates (symbols S* deliberately stay inside words).
    private static func isPunctuation(_ category: Unicode.GeneralCategory) -> Bool {
        switch category {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation,
             .closePunctuation, .initialPunctuation, .finalPunctuation,
             .otherPunctuation:
            return true
        default:
            return false
        }
    }

    /// The CJK ranges tokenizers' BertNormalizer treats as Chinese
    /// characters (isolated with surrounding spaces).
    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x20000...0x2A6DF,
             0x2A700...0x2B73F, 0x2B740...0x2B81F, 0x2B820...0x2CEAF,
             0xF900...0xFAFF, 0x2F800...0x2FA1F:
            return true
        default:
            return false
        }
    }

    // MARK: - Normalization (BertNormalizer, offset-preserving)

    /// One normalized scalar plus the original-scalar offset it came from
    /// (offset within the pre-token).
    private struct NormalizedScalar {
        let scalar: Unicode.Scalar
        let origin: Int
    }

    /// Lowercases, NFD-decomposes, strips combining marks, and drops
    /// control/format characters, remembering which original scalar each
    /// output scalar came from. (Bert order: lowercase first, then strip.)
    private func normalize<S: Sequence>(_ scalars: S) -> [NormalizedScalar] where S.Element == Unicode.Scalar {
        var out: [NormalizedScalar] = []
        for (origin, scalar) in scalars.enumerated() {
            let category = scalar.properties.generalCategory
            if category == .control || category == .format { continue }
            for lowered in String(scalar).lowercased().unicodeScalars {
                // NFD via the Foundation canonical decomposition of the
                // single scalar, then drop combining marks (Mn).
                let decomposed = String(String.UnicodeScalarView([lowered]))
                    .decomposedStringWithCanonicalMapping.unicodeScalars
                for piece in decomposed where piece.properties.generalCategory != .nonspacingMark {
                    out.append(NormalizedScalar(scalar: piece, origin: origin))
                }
            }
        }
        return out
    }

    // MARK: - WordPiece (greedy longest-match, ## continuation)

    private func wordPiece(_ range: Range<String.Index>, in text: String) -> [WordPieceToken] {
        let scalars = text.unicodeScalars
        let normalized = normalize(scalars[range])
        guard !normalized.isEmpty else { return [] }

        if normalized.count > maxInputCharsPerWord {
            return [WordPieceToken(id: unkID, range: range, isSpecial: false)]
        }

        var tokens: [WordPieceToken] = []
        var start = 0
        while start < normalized.count {
            var end = normalized.count
            var matchID: Int?
            while start < end {
                var piece = String(String.UnicodeScalarView(normalized[start..<end].map(\.scalar)))
                if start > 0 { piece = "##" + piece }
                if let id = vocab[piece] { matchID = id; break }
                end -= 1
            }
            guard let id = matchID else {
                // No piece matched at all: the whole word is [UNK].
                return [WordPieceToken(id: unkID, range: range, isSpecial: false)]
            }
            // Map the consumed normalized scalars back to original scalar
            // offsets; the token's range spans its first through last
            // originating scalar of the pre-token.
            let firstOrigin = normalized[start].origin
            let lastOrigin = normalized[end - 1].origin
            let lower = scalars.index(range.lowerBound, offsetBy: firstOrigin)
            let upper = scalars.index(range.lowerBound, offsetBy: lastOrigin + 1)
            tokens.append(WordPieceToken(id: id, range: lower..<upper, isSpecial: false))
            start = end
        }
        return tokens
    }
}
