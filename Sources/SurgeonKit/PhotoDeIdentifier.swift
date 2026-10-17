// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// PS-3 — THE EYES (part 2): face-aware de-identification inside the PHI
// Guardian's vocabulary. Faces are PHI; any teaching/export copy of a
// case photo must walk the SAME candidate discipline the text walk
// uses:
//
// - DETECTION IS APPLE'S, ON-DEVICE: VNDetectFaceRectanglesRequest
//   (Vision) — no network, no cloud, nothing leaves the machine
//   (ADR-003).
// - FACES ARE CANDIDATES: detection produces walk candidates with the
//   same id discipline (class + geometry, no content). An accept
//   applies the operator-chosen mask (eyes-only band or full-face
//   pixelation); a REJECT restores the ORIGINAL bytes, byte-equal.
// - A MISS IS NEVER A SILENT PASS: a photo where Vision finds no face
//   walks as `noFaceDetected` and the export gate REFUSES it until the
//   operator verifies it manually — the honest sentence, not a green
//   checkmark.
// - NOTHING EXPORTS WITHOUT THE WALK when faces are present: the
//   exporter refuses (naming the photos) until every face-bearing
//   photo carries a decision.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// The operator-chosen masking style, per export.
public enum PhotoDeIdStyle: String, CaseIterable, Codable, Sendable {
    case eyesBand
    case fullFace
}

/// One detected face as a walk candidate. Geometry is Vision's
/// normalized bounding box (origin bottom-left, 0…1); the id is the
/// same class-plus-coordinates discipline the text walk's ids use —
/// coordinates scaled ×10,000, no image content inside.
public struct PhotoDeIdCandidate: Equatable, Sendable, Identifiable {
    public let id: String
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(index: Int, x: Double, y: Double, width: Double, height: Double) {
        self.id = "photodeid:\(index):\(Int((x * 10_000).rounded())):\(Int((y * 10_000).rounded())):\(Int((width * 10_000).rounded())):\(Int((height * 10_000).rounded()))"
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// One photo's face walk: the candidates Vision found, in observation
/// order. An empty candidate list means NO face was detected — the
/// verify-manually state, never a silent pass.
public struct PhotoDeIdPhotoWalk: Equatable, Sendable {
    public let photoID: String
    public let candidates: [PhotoDeIdCandidate]

    public var hasFaces: Bool { !candidates.isEmpty }
}

/// The surgeon's decision on one walked photo — the text walk's
/// accept/reject vocabulary, photo edition.
public enum PhotoDeIdDecision: Equatable, Sendable {
    /// Accept: apply the mask (operator-chosen style).
    case mask(PhotoDeIdStyle)
    /// Reject: the ORIGINAL bytes stand, byte-equal.
    case restoreOriginal
}

/// One photo submitted for export: its bytes, its walk, its decision
/// (required when the walk found faces), and the operator's manual
/// verification (required when it did not).
public struct PhotoDeIdExportItem {
    public let photoID: String
    public let imageData: Data
    public let walk: PhotoDeIdPhotoWalk
    public let decision: PhotoDeIdDecision?
    public let manuallyVerified: Bool

    public init(photoID: String, imageData: Data, walk: PhotoDeIdPhotoWalk,
                decision: PhotoDeIdDecision? = nil, manuallyVerified: Bool = false) {
        self.photoID = photoID
        self.imageData = imageData
        self.walk = walk
        self.decision = decision
        self.manuallyVerified = manuallyVerified
    }
}

/// One exported photo: the bytes that may leave (masked), or the
/// untouched originals a restore decision stands on.
public struct PhotoDeIdExportedPhoto: Equatable, Sendable {
    public let photoID: String
    public let data: Data
    public let masked: Bool
}

public enum PhotoDeIdExportRefusal: Error, Equatable, CustomStringConvertible {
    /// Faces are present and the walk is not complete — NOTHING
    /// exports. Deterministic core vocabulary, check-pinned.
    case walkRequired(photoIDs: [String])
    /// Vision found no face and the operator has not verified the
    /// photo manually — the honest sentence, never a silent pass.
    case verificationRequired(photoIDs: [String])
    /// A chosen mask could not be rendered — the original bytes
    /// stand; nothing was exported.
    case maskRenderFailed(photoID: String)

    public var description: String {
        switch self {
        case .walkRequired(let photoIDs):
            return "Export refused: faces are present and the photo walk is not complete for \(photoIDs.joined(separator: ", ")). Decide every photo first; nothing was exported."
        case .verificationRequired(let photoIDs):
            return "Export refused: no face detected in \(photoIDs.joined(separator: ", ")) — verify manually before exporting. Nothing was exported."
        case .maskRenderFailed(let photoID):
            return "Export refused: the mask for photo '\(photoID)' could not be rendered. The original bytes stand; nothing was exported."
        }
    }
}

public enum PhotoDeIdError: Error, CustomStringConvertible {
    case undecodableImage(photoID: String)
    case maskRenderFailed(photoID: String)

    public var description: String {
        switch self {
        case .undecodableImage(let photoID):
            return "Photo '\(photoID)' could not be decoded as an image. Nothing was masked and nothing was exported."
        case .maskRenderFailed(let photoID):
            return "The mask for photo '\(photoID)' could not be rendered. The original bytes stand; nothing was exported."
        }
    }
}

public enum PhotoDeId {

    /// Run Vision's face-rectangles detection over one photo —
    /// on-device, no network. Zero results is a valid, honest outcome
    /// (`hasFaces == false`): the surface shows the verify-manually
    /// sentence and the export gate refuses until verified.
    public static func walk(photoID: String, imageData: Data) throws -> PhotoDeIdPhotoWalk {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(data: imageData, options: [:])
        try handler.perform([request])
        let observations: [VNFaceObservation] = request.results ?? []
        let candidates = observations.enumerated().map { index, observation in
            let box = observation.boundingBox
            return PhotoDeIdCandidate(index: index,
                                      x: box.origin.x, y: box.origin.y,
                                      width: box.width, height: box.height)
        }
        return PhotoDeIdPhotoWalk(photoID: photoID, candidates: candidates)
    }

    /// Apply the mask: deterministic software pixelation over each
    /// candidate's region (the eyes-only band, or the full face),
    /// re-encoded as PNG. Same input + candidates + style → same
    /// bytes; the stored original is never touched.
    public static func applyMask(to imageData: Data,
                                 candidates: [PhotoDeIdCandidate],
                                 style: PhotoDeIdStyle) throws -> Data {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw PhotoDeIdError.undecodableImage(photoID: "(bytes)")
        }
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw PhotoDeIdError.maskRenderFailed(photoID: "(bytes)")
        }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        for candidate in candidates {
            let face = pixelRect(candidate, width: width, height: height)
            let region = style == .fullFace ? face : eyesBand(of: face)
            pixelate(context, region: region)
        }

        guard let masked = context.makeImage() else {
            throw PhotoDeIdError.maskRenderFailed(photoID: "(bytes)")
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 1, nil) else {
            throw PhotoDeIdError.maskRenderFailed(photoID: "(bytes)")
        }
        CGImageDestinationAddImage(destination, masked, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw PhotoDeIdError.maskRenderFailed(photoID: "(bytes)")
        }
        return output as Data
    }

    /// Vision's normalized (bottom-left origin) box to pixels. The
    /// ARGB context shares Vision's origin, so no flip is needed.
    static func pixelRect(_ candidate: PhotoDeIdCandidate, width: Int, height: Int) -> CGRect {
        CGRect(x: candidate.x * Double(width),
               y: candidate.y * Double(height),
               width: candidate.width * Double(width),
               height: candidate.height * Double(height)).integral
    }

    /// The eyes-only band: the strip across the upper-middle of the
    /// face box where the eyes and brows sit — identity removed, the
    /// rest of the anatomy teaching-visible.
    static func eyesBand(of face: CGRect) -> CGRect {
        CGRect(x: face.minX,
               y: face.minY + face.height * 0.48,
               width: face.width,
               height: face.height * 0.30).integral
    }

    /// Deterministic pixelation: downscale the region through a tiny
    /// software context, then draw it back up with nearest-neighbor —
    /// blocky on purpose, identical on every run.
    static func pixelate(_ context: CGContext, region: CGRect) {
        let bounds = CGRect(x: 0, y: 0, width: context.width, height: context.height)
        let clamped = region.intersection(bounds)
        guard clamped.width >= 8, clamped.height >= 8,
              let crop = context.makeImage()?.cropping(to: clamped) else { return }
        let smallWidth = max(1, Int(clamped.width) / 16)
        let smallHeight = max(1, Int(clamped.height) / 16)
        guard let small = CGContext(data: nil, width: smallWidth, height: smallHeight,
                                    bitsPerComponent: 8, bytesPerRow: smallWidth * 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        small.interpolationQuality = .medium
        small.draw(crop, in: CGRect(x: 0, y: 0, width: smallWidth, height: smallHeight))
        guard let tiny = small.makeImage() else { return }
        context.interpolationQuality = .none
        context.draw(tiny, in: clamped)
    }
}

/// The export gate: the ONLY path de-identified photo bytes leave
/// through. Faces present without a decision → refuse, naming the
/// photos. No face without manual verification → refuse. A restore
/// decision returns the ORIGINAL bytes unchanged.
public enum PhotoDeIdExporter {

    public static func export(_ items: [PhotoDeIdExportItem])
        -> Result<[PhotoDeIdExportedPhoto], PhotoDeIdExportRefusal> {
        // THE WALK GATE (PS-3): nothing exports without the walk when
        // faces are present — and a detection miss is never a pass.
        let undecided = items.filter { $0.walk.hasFaces && $0.decision == nil }.map(\.photoID)
        if !undecided.isEmpty {
            return .failure(.walkRequired(photoIDs: undecided.sorted()))
        }
        let unverified = items.filter { !$0.walk.hasFaces && !$0.manuallyVerified }.map(\.photoID)
        if !unverified.isEmpty {
            return .failure(.verificationRequired(photoIDs: unverified.sorted()))
        }

        var exported: [PhotoDeIdExportedPhoto] = []
        for item in items {
            switch item.decision {
            case .restoreOriginal, nil:
                // Reject restores the ORIGINAL bytes, byte-equal (nil
                // only survives here for no-face photos, which are
                // verified above).
                exported.append(PhotoDeIdExportedPhoto(photoID: item.photoID,
                                                       data: item.imageData, masked: false))
            case .mask(let style):
                guard let masked = try? PhotoDeId.applyMask(to: item.imageData,
                                                            candidates: item.walk.candidates,
                                                            style: style) else {
                    return .failure(.maskRenderFailed(photoID: item.photoID))
                }
                exported.append(PhotoDeIdExportedPhoto(photoID: item.photoID,
                                                       data: masked, masked: true))
            }
        }
        return .success(exported)
    }
}
