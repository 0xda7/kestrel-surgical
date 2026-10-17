// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// PS-3 — THE EYES (part 1, app layer): the standardized photo capture
// sheet. Pick the procedure class's protocol → a guided checklist with
// one row per named angle → photos arrive by file import (NSOpenPanel,
// multiple) or by camera (AVFoundation still capture, permission-gated
// with the honest refusal sentence). Every photo lands under the
// CASE's own directory through `CasePhotoCustody` — sealed beside the
// case with the case's key envelope, named angle-code + timestamp,
// never a patient name.
//
// The sheet records ONE content-free audit entry per filing action
// (`photosCaptured`; protocol id; count) — committed only after the
// files landed. Zero macOS alerts: every refusal is selectable
// in-content text.

import AppKit
import AVFoundation
import SurgeonKit
import SwiftUI
import UniformTypeIdentifiers

/// The capture sheet's controller: protocol selection, the angle
/// checklist's filed counts, and the import/camera paths. All custody
/// and audit decisions live in SurgeonKit (`CasePhotoCustody`,
/// `PhotoProtocolCatalog`, `AuditLogStore`); this layer picks files,
/// gates the camera, and surfaces refusals verbatim.
@MainActor
final class PhotoCaptureController: ObservableObject {

    /// Filed-count per angle code, refreshed from custody after every
    /// filing action — the checklist's check-offs.
    @Published private(set) var filedByAngle: [String: Int] = [:]
    @Published var selectedProtocolID: String = PhotoProtocolCatalog.all.first!.id
    @Published var selectedCaseID: String?

    /// A custody/store refusal, verbatim — selectable, never an alert.
    @Published var refusalMessage: String?
    /// True when camera access was denied or unavailable — the honest
    /// refusal sentence renders until dismissed.
    @Published var cameraRefused = false
    @Published var auditNotice: String?
    @Published private(set) var lastFiledCount = 0

    private let cases: CasesController
    private let audit = AuditLogStore(directory: AuditLogStore.defaultDirectory())

    init(cases: CasesController) {
        self.cases = cases
        selectedCaseID = cases.currentCaseID ?? cases.summaries.first?.id
        refreshChecklist()
    }

    var selectedProtocol: PhotoProtocol {
        PhotoProtocolCatalog.photoProtocol(forClass: selectedProtocolID) ?? PhotoProtocolCatalog.all[0]
    }

    var custody: CasePhotoCustody? {
        selectedCaseID.flatMap { cases.photoCustody(for: $0) }
    }

    func refreshChecklist() {
        guard let custody else {
            filedByAngle = [:]
            return
        }
        var counts: [String: Int] = [:]
        for name in custody.list() {
            let code = String(name.prefix(while: { $0 != "-" }))
            counts[code, default: 0] += 1
        }
        filedByAngle = counts
    }

    // MARK: - Import (local files only — the open panel, nothing else)

    /// Import one or more local image files for one angle. Cancel is a
    /// no-op; every refusal surfaces its sentence.
    func importFiles(for angle: PhotoProtocolAngle) {
        guard let custody else {
            refusalMessage = PhotoCaptureController.storeUnavailableSentence
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        var filed = 0
        var firstRefusal: String?
        for url in panel.urls {
            do {
                let data = try Data(contentsOf: url)
                _ = try custody.store(data, angleCode: angle.code, capturedAt: Date())
                filed += 1
            } catch {
                firstRefusal = firstRefusal ?? "\(error)"
            }
        }
        commit(filed: filed, refusal: firstRefusal)
    }

    // MARK: - Camera (AVFoundation still capture, permission-gated)

    /// Capture this angle from the camera. The camera is opened ONLY
    /// after video authorization stands; a denial (or no camera) is the
    /// honest refusal sentence — nothing is captured, nothing guesses.
    func captureFromCamera(for angle: PhotoProtocolAngle) async {
        cameraRefused = false
        guard let custody else {
            refusalMessage = PhotoCaptureController.storeUnavailableSentence
            return
        }
        let granted = await Self.resolveCameraPermission()
        guard granted else {
            cameraRefused = true
            return
        }
        do {
            let data = try await CameraStillCapture.captureStill()
            _ = try custody.store(data, angleCode: angle.code, capturedAt: Date())
            commit(filed: 1, refusal: nil)
        } catch {
            cameraRefused = true
            refusalMessage = "\(error)"
        }
    }

    /// Probe video authorization, prompting only where the system
    /// still allows a prompt. Restricted/denied/unknown refuses.
    private static func resolveCameraPermission() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                AVCaptureDevice.requestAccess(for: .video) { continuation.resume(returning: $0) }
            }
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    // MARK: - The one content-free audit entry

    /// After files land: refresh the checklist and record the ONE
    /// content-free entry — `photosCaptured` with the protocol id and
    /// the count. Committed only on filed > 0; an audit refusal is
    /// surfaced, never swallowed, and never blocks the filing itself.
    private func commit(filed: Int, refusal: String?) {
        refreshChecklist()
        if let refusal {
            refusalMessage = refusal
        }
        guard filed > 0 else { return }
        lastFiledCount = filed
        do {
            try audit.append(kind: .photosCaptured, timestamp: Date(),
                             detail: "protocol=\(selectedProtocolID);count=\(filed)")
        } catch {
            auditNotice = "\(error)"
        }
    }

    private static let storeUnavailableSentence =
        "The case's photo custody is unavailable (the case store or its key could not be opened). Nothing was filed; photos are only ever written under a case's own custody."
}

/// AVFoundation still capture, on-device: one photo, returned as bytes.
/// No network, no cloud — the session reads the camera and stops.
final class CameraStillCapture: NSObject, AVCapturePhotoCaptureDelegate {

    enum CaptureError: Error, CustomStringConvertible {
        case cameraUnavailable
        case sessionRefused(String)
        case captureRefused(String)

        var description: String {
            switch self {
            case .cameraUnavailable:
                return "No camera is available on this Mac. Nothing was captured; import files instead."
            case .sessionRefused(let reason):
                return "The camera session could not start (\(reason)). Nothing was captured."
            case .captureRefused(let reason):
                return "The camera refused the still capture (\(reason)). Nothing was captured."
            }
        }
    }

    private let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "com.northlatch.kestrel-surgical.camera")

    static func captureStill() async throws -> Data {
        let capture = CameraStillCapture()
        return try await capture.run()
    }

    private func run() async throws -> Data {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified)
            ?? AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device) else {
            throw CaptureError.cameraUnavailable
        }
        var configured: Error?
        queue.sync {
            session.beginConfiguration()
            session.sessionPreset = .photo
            guard session.canAddInput(input) else {
                configured = CaptureError.sessionRefused("input refused")
                return
            }
            session.addInput(input)
            guard session.canAddOutput(output) else {
                configured = CaptureError.sessionRefused("output refused")
                return
            }
            session.addOutput(output)
            session.commitConfiguration()
        }
        if let configured {
            throw configured
        }
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            queue.async {
                self.session.startRunning()
                self.output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
            }
        }
    }

    private var continuation: CheckedContinuation<Data, Error>?
    private var delivered = false

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        queue.async {
            self.session.stopRunning()
            guard self.delivered == false else { return }
            self.delivered = true
            if let error {
                self.continuation?.resume(throwing: CaptureError.captureRefused(error.localizedDescription))
            } else if let data = photo.fileDataRepresentation() {
                self.continuation?.resume(returning: data)
            } else {
                self.continuation?.resume(throwing: CaptureError.captureRefused("no image bytes"))
            }
            self.continuation = nil
        }
    }
}

/// The standardized photo capture sheet: protocol picker → angle
/// checklist → import or camera per row. Every string reads the live
/// language through AppChrome.
struct PhotoCaptureSheet: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var cases: CasesController
    @StateObject private var controller: PhotoCaptureController

    init(cases: CasesController) {
        self.cases = cases
        _controller = StateObject(wrappedValue: PhotoCaptureController(cases: cases))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if cases.summaries.isEmpty {
                emptyState
            } else {
                checklist
            }
            Divider()
            footer
        }
        .frame(minWidth: 640, minHeight: 520)
        .inlineNotice(
            title: chrome.s(controller.cameraRefused ? .photoCaptureCameraRefused : .photoCaptureStoreRefusedTitle),
            message: controller.cameraRefused
                ? chrome.s(.photoCaptureCameraRefused)
                : (controller.refusalMessage ?? controller.auditNotice ?? ""),
            onDismiss: {
                controller.cameraRefused = false
                controller.refusalMessage = nil
                controller.auditNotice = nil
            })
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text(chrome.s(.photoCaptureTitle))
                    .font(.title2.bold())
                Spacer()
                casePicker
                protocolPicker
            }
            Text(chrome.s(.photoCaptureIntro))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var casePicker: some View {
        Picker(chrome.s(.photoCaptureCaseLabel), selection: Binding(
            get: { controller.selectedCaseID ?? "" },
            set: {
                controller.selectedCaseID = $0.isEmpty ? nil : $0
                controller.refreshChecklist()
            })) {
            ForEach(cases.summaries) { summary in
                Text(summary.title).tag(Optional(summary.id))
            }
        }
        .help(chrome.s(.photoCaptureCaseLabel))
    }

    private var protocolPicker: some View {
        Picker(chrome.s(.photoCaptureProtocolLabel), selection: $controller.selectedProtocolID) {
            ForEach(PhotoProtocolCatalog.all, id: \.id) { photoProtocol in
                Text(chrome.s(photoProtocol.classNameKey)).tag(photoProtocol.id)
            }
        }
        .help(chrome.s(.photoCaptureProtocolLabel))
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "camera.on.rectangle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(chrome.s(.photoCaptureNoCases))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var checklist: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(chrome.s(.photoCaptureChecklistHeading))
                    .font(.headline)
                ForEach(controller.selectedProtocol.angles, id: \.code) { angle in
                    angleRow(angle)
                }
                if controller.lastFiledCount > 0 {
                    Text(String(format: chrome.s(.photoCaptureFiledFormat), controller.lastFiledCount))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func angleRow(_ angle: PhotoProtocolAngle) -> some View {
        HStack(spacing: 12) {
            Image(systemName: filedCount(angle) > 0 ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(filedCount(angle) > 0 ? Color.green : Color.secondary)
                .help(chrome.s(angle.nameKey))
            VStack(alignment: .leading, spacing: 2) {
                Text(chrome.s(angle.nameKey))
                    .font(.body.bold())
                Text("\(angle.code) · \(String(format: chrome.s(.photoCaptureCapturedCountFormat), filedCount(angle)))")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            Button(chrome.s(.photoCaptureImportButton)) {
                controller.importFiles(for: angle)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(chrome.s(.photoCaptureImportHelp))
            Button(chrome.s(.photoCaptureCameraButton)) {
                Task { await controller.captureFromCamera(for: angle) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(chrome.s(.photoCaptureCameraHelp))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
    }

    private func filedCount(_ angle: PhotoProtocolAngle) -> Int {
        controller.filedByAngle[angle.code] ?? 0
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button(chrome.s(.photoCaptureDoneButton)) {
                cases.showPhotoSheet = false
            }
            .keyboardShortcut(.defaultAction)
            .help(chrome.s(.photoCaptureDoneButton))
        }
        .padding(12)
    }
}
