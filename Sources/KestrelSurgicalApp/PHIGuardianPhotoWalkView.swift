// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// PS-3 — THE EYES (part 2, app layer): the PHI Guardian's photo-walk
// surface. The case's photos (per-case custody) are listed with a
// per-photo de-ID preview: Vision detection runs on-device, faces
// render as candidates with a mask decision (eyes-only band or
// full-face pixelation — or Keep original, which restores the ORIGINAL
// bytes), and a detection miss shows the honest sentence and asks for
// manual verification. NOTHING exports without the walk when faces
// are present — `PhotoDeIdExporter` is the only door out and the
// refusal renders as selectable text, never a macOS alert.

import AppKit
import AVFoundation
import SurgeonKit
import SwiftUI
import UniformTypeIdentifiers

/// One walked photo on screen: the custody file name, the decrypted
/// bytes (never written anywhere new), the face walk, the operator's
/// decision, and the no-face verification state.
@MainActor
final class PHIGuardianPhotoWalkController: ObservableObject {

    struct WalkedPhoto: Identifiable {
        let fileName: String
        let imageData: Data
        let walk: PhotoDeIdPhotoWalk
        var decision: PhotoDeIdDecision?
        var verified = false

        var id: String { fileName }
    }

    @Published var caseID: String?
    @Published private(set) var photos: [WalkedPhoto] = []
    @Published var walkRefusal: String?
    @Published var exportRefusal: String?
    @Published private(set) var exportDoneBytes = 0

    private let cases: CasesController

    init(cases: CasesController) {
        self.cases = cases
        caseID = cases.currentCaseID ?? cases.summaries.first?.id
    }

    private var custody: CasePhotoCustody? {
        caseID.flatMap { cases.photoCustody(for: $0) }
    }

    /// List the case's photos and run the face walk over each one —
    /// detection is Apple's, on-device. A photo that cannot be opened
    /// or decoded surfaces its refusal; the rest of the walk stands.
    func reload() {
        photos = []
        exportRefusal = nil
        walkRefusal = nil
        guard let custody else { return }
        var walked: [WalkedPhoto] = []
        for fileName in custody.list() {
            do {
                let data = try custody.load(fileName)
                let walk = try PhotoDeId.walk(photoID: fileName, imageData: data)
                walked.append(WalkedPhoto(fileName: fileName, imageData: data, walk: walk))
            } catch {
                walkRefusal = "\(error)"
            }
        }
        photos = walked
    }

    /// The per-photo mask decision (the text walk's accept/reject).
    func decide(_ decision: PhotoDeIdDecision?, on fileName: String) {
        guard let index = photos.firstIndex(where: { $0.fileName == fileName }) else { return }
        photos[index].decision = decision
    }

    /// The manual verification a no-face photo needs before export.
    func toggleVerification(on fileName: String) {
        guard let index = photos.firstIndex(where: { $0.fileName == fileName }) else { return }
        photos[index].verified.toggle()
    }

    /// Export one photo's de-identified copy through the walk gate.
    /// The operator picks the destination (save panel); the gate is
    /// `PhotoDeIdExporter`'s — faces without a decision refuse, an
    /// unverified no-face photo refuses, and a restore decision
    /// returns the ORIGINAL bytes unchanged.
    func export(_ photo: WalkedPhoto) {
        exportRefusal = nil
        exportDoneBytes = 0
        let item = PhotoDeIdExportItem(photoID: photo.fileName,
                                       imageData: photo.imageData,
                                       walk: photo.walk,
                                       decision: photo.decision,
                                       manuallyVerified: photo.verified)
        let result = PhotoDeIdExporter.export([item])
        switch result {
        case .failure(let refusal):
            exportRefusal = "\(refusal)"
            return
        case .success(let exported):
            guard let first = exported.first else { return }
            let panel = NSSavePanel()
            panel.canCreateDirectories = true
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = proposedName(for: photo.fileName, masked: first.masked)
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                try first.data.write(to: url, options: .atomic)
                exportDoneBytes = first.data.count
            } catch {
                exportRefusal = "\(error)"
            }
        }
    }

    /// The export copy's name: the custody name plus a `-deid` (or
    /// `-orig` for restored originals) marker and a .png extension —
    /// still no patient name, ever.
    private func proposedName(for fileName: String, masked: Bool) -> String {
        let stem = (fileName as NSString).deletingPathExtension
        return "\(stem)-\(masked ? "deid" : "orig").png"
    }
}

/// The photo-walk surface: the case picker, the per-photo cards
/// (thumbnail preview, face count or the honest no-face sentence, the
/// mask decision, verification toggle), and the gated export.
struct PHIGuardianPhotoWalkView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var cases: CasesController
    @StateObject private var controller: PHIGuardianPhotoWalkController

    init(cases: CasesController) {
        self.cases = cases
        _controller = StateObject(wrappedValue: PHIGuardianPhotoWalkController(cases: cases))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if cases.summaries.isEmpty {
                emptyState
            } else {
                photoList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { controller.reload() }
        .inlineNotice(
            title: chrome.s(.phiguardPhotoExportRefusedTitle),
            message: controller.exportRefusal ?? controller.walkRefusal ?? "",
            onDismiss: {
                controller.exportRefusal = nil
                controller.walkRefusal = nil
            })
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text(chrome.s(.phiguardPhotosTitle))
                    .font(.title2.bold())
                Spacer()
                Picker(chrome.s(.phiguardPhotosCaseLabel), selection: Binding(
                    get: { controller.caseID ?? "" },
                    set: {
                        controller.caseID = $0.isEmpty ? nil : $0
                        controller.reload()
                    })) {
                    ForEach(cases.summaries) { summary in
                        Text(summary.title).tag(Optional(summary.id))
                    }
                }
                .help(chrome.s(.phiguardPhotosCaseLabel))
            }
            Text(chrome.s(.phiguardPhotosIntro))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if controller.exportDoneBytes > 0 {
                Text(String(format: chrome.s(.phiguardPhotoExportDoneFormat), controller.exportDoneBytes))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(chrome.s(.phiguardPhotosEmpty))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var photoList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if controller.photos.isEmpty {
                    Text(chrome.s(.phiguardPhotosEmpty))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } else {
                    ForEach(controller.photos) { photo in
                        photoCard(photo)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func photoCard(_ photo: PHIGuardianPhotoWalkController.WalkedPhoto) -> some View {
        HStack(alignment: .top, spacing: 14) {
            thumbnail(photo)
            VStack(alignment: .leading, spacing: 6) {
                Text(photo.fileName)
                    .font(.system(.body, design: .monospaced).bold())
                    .textSelection(.enabled)
                if photo.walk.hasFaces {
                    Text(String(format: chrome.s(.phiguardPhotoFacesFormat), photo.walk.candidates.count))
                        .font(.callout)
                        .textSelection(.enabled)
                    decisionPicker(photo)
                } else {
                    Text(chrome.s(.phiguardPhotoNoFaceSentence))
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                    Toggle(chrome.s(.phiguardPhotoNoFaceVerifyToggle), isOn: Binding(
                        get: { photo.verified },
                        set: { _ in controller.toggleVerification(on: photo.fileName) }))
                        .help(chrome.s(.phiguardPhotoNoFaceVerifyToggle))
                }
            }
            Spacer()
            Button(chrome.s(.phiguardPhotoExportButton)) {
                controller.export(photo)
            }
            .buttonStyle(.bordered)
            .help(chrome.s(.phiguardPhotoExportHelp))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
    }

    /// The de-ID preview: the decrypted thumbnail, or the masked
    /// preview once a mask decision stands (same mask, same bytes the
    /// export would write).
    private func thumbnail(_ photo: PHIGuardianPhotoWalkController.WalkedPhoto) -> some View {
        let previewData = maskedPreviewData(photo)
        return Group {
        if let image = NSImage(data: previewData) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .help(chrome.s(.phiguardPhotoStyleLabel))
        } else {
            Image(systemName: "photo")
                .font(.title)
                .foregroundStyle(.secondary)
                .frame(width: 96, height: 96)
                .help(chrome.s(.phiguardPhotoStyleLabel))
        }
        }
    }

    /// The preview bytes: masked when a mask decision stands (the same
    /// mask the export would write), otherwise the decrypted original.
    private func maskedPreviewData(_ photo: PHIGuardianPhotoWalkController.WalkedPhoto) -> Data {
        if case .mask(let style) = photo.decision {
            return (try? PhotoDeId.applyMask(to: photo.imageData,
                                             candidates: photo.walk.candidates,
                                             style: style)) ?? photo.imageData
        }
        return photo.imageData
    }

    /// The mask decision for one photo: masking style or Keep original
    /// (the reject that restores the original bytes).
    private func decisionPicker(_ photo: PHIGuardianPhotoWalkController.WalkedPhoto) -> some View {
        Picker(chrome.s(.phiguardPhotoStyleLabel), selection: Binding(
            get: { photo.decision.map(Self.choice) ?? "" },
            set: { controller.decide(Self.decision(for: $0), on: photo.fileName) })) {
            Text(chrome.s(.phiguardPhotoMaskFull)).tag(PhotoDeIdStyle.fullFace.choiceTag)
            Text(chrome.s(.phiguardPhotoMaskEyes)).tag(PhotoDeIdStyle.eyesBand.choiceTag)
            Text(chrome.s(.phiguardPhotoRestore)).tag("restore")
            Text(chrome.s(.phiguardPhotoStyleLabel)).tag("")
        }
        .help(chrome.s(.phiguardPhotoStyleLabel))
    }

    private static let fullFaceTag = "full"
    private static let eyesBandTag = "eyes"
    private static let restoreTag = "restore"

    private static func choice(_ decision: PhotoDeIdDecision) -> String {
        switch decision {
        case .mask(.fullFace): return fullFaceTag
        case .mask(.eyesBand): return eyesBandTag
        case .restoreOriginal: return restoreTag
        }
    }

    private static func decision(for tag: String) -> PhotoDeIdDecision? {
        switch tag {
        case fullFaceTag: return .mask(.fullFace)
        case eyesBandTag: return .mask(.eyesBand)
        case restoreTag: return .restoreOriginal
        default: return nil
        }
    }
}

private extension PhotoDeIdStyle {
    var choiceTag: String {
        switch self {
        case .fullFace: return "full"
        case .eyesBand: return "eyes"
        }
    }
}
