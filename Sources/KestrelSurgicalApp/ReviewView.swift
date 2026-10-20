// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// Step 2: everything the parse produced, editable, with the core's
/// refusals in the surgeon's face and the note preview live. Every edit
/// goes through the engine (`apply`); this view never mutates a fragment
/// directly, so check-gated validation is the only path to a note.
/// Engine refusal banners stay in the engine's pinned clinical
/// vocabulary; every chrome string follows the live language.
struct ReviewView: View {
    // PS-1 — the surgeon-attested safety state (VTE factors + nicotine
    // status). Attested here, computed by the engine, recorded by the
    // sentences below — never inferred from free text.
    @State private var showingDoseSheet = false
    // PS-5 — the pre-op packet command (the same sheet Cases opens).
    @State private var showPacketSheet = false
    @ObservedObject var model: ScribeModel
    @ObservedObject var practice: PracticeSettingsController
    @EnvironmentObject var chrome: ChromeLanguage
    // PS-2 — the device registry + discrepancy re-reader surface state.
    @EnvironmentObject var devices: DevicesController

    var body: some View {
        if let parse = model.parse {
            HSplitView {
                fieldsPane
                    .frame(minWidth: 340, idealWidth: 400, maxWidth: 520)
                auditPane(parse)
                    .frame(minWidth: 380, maxWidth: .infinity)
            }
            .sheet(isPresented: $showPacketSheet) {
                if let procedure = model.parse?.procedure {
                    PreOpPacketSheet(model: model, practice: practice, procedure: procedure)
                }
            }
        } else {
            // Unreachable through the navigation gate (review requires a
            // parse); rendered honestly rather than crashing if the flow is
            // ever extended.
            Text(chrome.s(.reviewNothingParsed))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Editable fields

    private var fieldsPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                procedureSection
                lateralitySection
                clinicalEntitySection
                safetySection
                devicesSection
                fieldRow(chrome.s(.fieldPreop), text: preopBinding)
                fieldRow(chrome.s(.fieldPostop), text: postopBinding)
                fieldRow(chrome.s(.fieldEBL), text: eblBinding)
                fieldRow(chrome.s(.fieldTourniquet), text: tourniquetBinding)
                fieldRow(chrome.s(.fieldComplications), text: complicationsBinding)
                fieldRow(chrome.s(.fieldDressing), text: dressingBinding)
                fieldRow(chrome.s(.fieldDisposition), text: dispositionBinding)
                devicesFrozenCaption
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The matched procedure, or the library picker when nothing matched —
    /// the refusal doctrine made clickable: the core refuses to guess, the
    /// surgeon chooses.
    @ViewBuilder
    private var procedureSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            rowLabel(chrome.s(.fieldProcedure))
            if let procedure = model.parse?.procedure {
                Label(procedure.name, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button {
                    showPacketSheet = true
                } label: {
                    Label(chrome.s(.packetCommandTitle), systemImage: "clipboard.and.list.bullet")
                }
                .buttonStyle(.borderless)
                .help(chrome.s(.packetCommandTitle))
            } else {
                Picker(chrome.s(.fieldProcedure), selection: procedureBinding) {
                    Text(chrome.s(.fieldChoose)).tag("")
                    // Built-ins first, the practice's active customs
                    // after (deprecated hidden — the manager's
                    // deprecate-hides-from-new-cases semantic).
                    ForEach(model.procedureCatalog.available) { procedure in
                        Text(procedure.name).tag(procedure.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(chrome.s(.fieldProcedure))
                .accessibilityHint(chrome.s(.procedurePickerHint))
            }
        }
    }

    private var procedureBinding: Binding<String> {
        Binding(
            get: { model.parse?.procedure?.id ?? "" },
            set: { id in
                guard !id.isEmpty else { return }
                model.apply(.selectProcedure(id: id))
            })
    }

    private var lateralitySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            rowLabel(chrome.s(.fieldLaterality))
            Picker(chrome.s(.fieldLaterality), selection: lateralityBinding) {
                Text(chrome.s(.sideLeft)).tag("left")
                Text(chrome.s(.sideRight)).tag("right")
                Text(chrome.s(.sideBilateral)).tag("bilateral")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(chrome.s(.fieldLaterality))
            lateralityFootnote
        }
    }

    /// The footnote states the library's laterality rule for the chosen
    /// procedure, so the surgeon knows WHY a picker is offered or absent
    /// before the note ever refuses.
    @ViewBuilder
    private var lateralityFootnote: some View {
        switch model.parse?.procedure?.laterality {
        case .some(.required):
            caption(chrome.s(.lateralityRequiredNote))
        case .some(.optional):
            caption(chrome.s(.lateralityOptionalNote))
        case .some(.none):
            caption(chrome.s(.lateralityNoneNote))
        case nil:
            caption(chrome.s(.lateralityNoProcedureNote))
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private var lateralityBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.laterality ?? "" },
            set: { side in model.apply(.setLaterality(side)) })
    }

    // MARK: - PS-2 — the Devices section (add/edit rows before signing;
    // rows ride the note's structured device fields)

    private var deviceRows: [DeviceRecord] {
        model.parse?.fragments.devices ?? []
    }

    @ViewBuilder
    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            rowLabel(chrome.s(.devicesHeading))
            caption(chrome.s(.devicesIntro))
            if deviceRows.isEmpty {
                caption(chrome.s(.devicesEmptyNote))
            } else {
                ForEach(deviceRows) { device in
                    deviceRow(device)
                }
            }
            Button {
                model.apply(.setDevices(deviceRows + [DeviceRecord()]))
            } label: {
                Label(chrome.s(.devicesAddButton), systemImage: "plus.circle")
            }
            .buttonStyle(.borderless)
            .help(chrome.s(.devicesAddButton))
            ForEach(devices.registryNotices, id: \.self) { notice in
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// One device row's editable fields. Every edit rides the engine's
    /// `setDevices` (the same path every other review field takes);
    /// committing a field (submit) syncs the row into the encrypted
    /// per-case registry, where recording is audited content-free.
    private func deviceRow(_ device: DeviceRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            deviceField(chrome.s(.devicesManufacturerField), device: device, field: \.manufacturer)
            deviceField(chrome.s(.devicesCatalogField), device: device, field: \.catalogNumber)
            deviceField(chrome.s(.devicesSizeProfileField), device: device, field: \.sizeOrProfile)
            HStack(spacing: 8) {
                deviceField(chrome.s(.devicesLotField), device: device, field: \.lot)
                deviceField(chrome.s(.devicesSerialField), device: device, field: \.serialNumber)
            }
            HStack(spacing: 8) {
                Picker(chrome.s(.devicesSideField), selection: deviceSideBinding(device)) {
                    Text(chrome.s(.sideLeft)).tag(DeviceSide.left)
                    Text(chrome.s(.sideRight)).tag(DeviceSide.right)
                    Text(chrome.s(.devicesSideNone)).tag(DeviceSide.none)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel(chrome.s(.devicesSideField))
                deviceField(chrome.s(.devicesSiteField), device: device, field: \.siteDescription)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
    }

    private func deviceField(_ title: String, device: DeviceRecord,
                             field: WritableKeyPath<DeviceRecord, String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            rowLabel(title)
            TextField(title, text: deviceTextBinding(device, field: field))
                .textFieldStyle(.roundedBorder)
                .onSubmit { syncDevicesToRegistry() }
        }
    }

    private func deviceTextBinding(_ device: DeviceRecord,
                                   field: WritableKeyPath<DeviceRecord, String>) -> Binding<String> {
        Binding(
            get: {
                deviceRows.first { $0.id == device.id }?[keyPath: field] ?? ""
            },
            set: { text in
                var rows = deviceRows
                guard let index = rows.firstIndex(where: { $0.id == device.id }) else { return }
                rows[index][keyPath: field] = text
                model.apply(.setDevices(rows))
            })
    }

    private func deviceSideBinding(_ device: DeviceRecord) -> Binding<DeviceSide> {
        Binding(
            get: { deviceRows.first { $0.id == device.id }?.side ?? .none },
            set: { side in
                var rows = deviceRows
                guard let index = rows.firstIndex(where: { $0.id == device.id }) else { return }
                rows[index].side = side
                model.apply(.setDevices(rows))
                syncDevicesToRegistry()
            })
    }

    private func syncDevicesToRegistry() {
        devices.syncRegistry(rows: deviceRows, forCase: model.boundCaseID)
    }

    private var devicesFrozenCaption: some View {
        caption(chrome.s(.devicesFrozenNote))
    }

    private func fieldRow(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            rowLabel(title)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func rowLabel(_ title: String) -> some View {
        Text(title)
            .font(.caption.smallCaps())
            .foregroundStyle(.secondary)
    }

    // MARK: - Field bindings (get renders the parse; set goes through the
    // engine, never around it)

    private var preopBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.preopDiagnosis ?? "" },
            set: { model.apply(.setPreopDiagnosis($0)) })
    }

    private var postopBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.postopDiagnosis ?? "" },
            set: { model.apply(.setPostopDiagnosis($0)) })
    }

    private var complicationsBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.complications ?? "" },
            set: { model.apply(.setComplications($0)) })
    }

    private var dressingBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.dressing ?? "" },
            set: { model.apply(.setDressing($0)) })
    }

    private var dispositionBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.disposition ?? "" },
            set: { model.apply(.setDisposition($0)) })
    }

    private var eblBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.ebmL.map(String.init) ?? "" },
            set: { text in
                guard let value = Int(text.trimmingCharacters(in: .whitespaces)) else { return }
                model.apply(.setEBL(value))
            })
    }

    private var tourniquetBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.tourniquetMinutes.map(String.init) ?? "" },
            set: { text in
                guard let value = Int(text.trimmingCharacters(in: .whitespaces)) else { return }
                model.apply(.setTourniquetMinutes(value))
            })
    }

    // MARK: - Refusals, coding, live note

    private func auditPane(_ parse: ScribeParse) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    refusalBanners(parse)
                    augmentationSection
                    codingSection
                    interlockSection
                    devicesRereadSection
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            notePreview
                .frame(height: 230)
        }
    }

    @ViewBuilder
    private func refusalBanners(_ parse: ScribeParse) -> some View {
        if !parse.refusals.isEmpty {
            ForEach(parse.refusals, id: \.self) { refusal in
                warningBanner(refusal)
            }
        }
    }

    // MARK: - Quarantined AI suggestions (mission 2.3)
    // MARK: - Quarantined AI suggestions (mission 2.3)

    /// The augmentation surface: field-by-field suggestions from the
    /// four passes, each a structured diff the surgeon accepts or
    /// rejects. NOTHING applies without the toggle — accepted values
    /// ride the pipeline's override machinery and stamp
    /// `.modelAssisted`; unaccepted or rejected suggestions never
    /// touch the note (G5).
    @ViewBuilder
    private var augmentationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(chrome.s(.augSuggestHeading))
                    .font(.headline)
                Spacer()
                Button(chrome.s(.augGetSuggestions)) { model.requestAugmentation() }
                    .disabled(model.augmentation.phase == .running)
                    .help(chrome.s(.augGetSuggestionsHelp))
            }
            switch model.augmentation.phase {
            case .idle:
                EmptyView()
            case .running:
                caption(chrome.s(.augRunning))
            case .reported:
                augmentationBody
            }
        }
    }

    @ViewBuilder
    private var augmentationBody: some View {
        caption(chrome.s(.augQuarantineNote))
        if !model.augmentationSuggestions.isEmpty {
            ForEach(model.augmentationSuggestions) { suggestion in
                augmentationCard(suggestion)
            }
        }
        if let report = model.augmentation.report,
           report.outcomes.contains(where: { $0.notice != nil }) {
            Text(chrome.s(.augNoticesHeading))
                .font(.caption.smallCaps())
                .foregroundStyle(.secondary)
            ForEach(report.outcomes.filter { $0.notice != nil }, id: \.pass) { outcome in
                // Honest sentences from the core — data, not chrome;
                // rendered verbatim like the engine's refusals.
                Text(outcome.notice ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            // Diagnostics live behind ONE collapsed row — the screen
            // stays as clean as the shipped original; the raw answers
            // exist only when the operator opens them.
            let rawAnswers = report.outcomes.filter { $0.rawAnswer != nil }
            if !rawAnswers.isEmpty {
                DisclosureGroup(chrome.s(.augShowRawAnswer)) {
                    ForEach(rawAnswers, id: \.pass) { outcome in
                        Text(outcome.pass.label)
                            .font(.caption.smallCaps())
                            .foregroundStyle(.secondary)
                        Text(outcome.rawAnswer ?? "")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 4)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        if !model.augmentationDropNotices.isEmpty {
            // Wave-2 review (F2/F3): orphaned or dropped acceptances
            // surface here — never silent, never re-keyed.
            ForEach(model.augmentationDropNotices, id: \.self) { notice in
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    /// One suggestion card: the pass, the field, current → proposed,
    /// the rationale, and the accept toggle that is the only path from
    /// suggestion to note. An accepted (applied) card shows its
    /// model-assisted tag.
    private func augmentationCard(_ suggestion: FieldSuggestion) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    passTag(suggestion.pass)
                    Text(fieldLabel(suggestion.field))
                        .font(.caption.smallCaps())
                        .foregroundStyle(.secondary)
                    if model.isApplied(suggestion) {
                        Text(chrome.s(.augModelAssistedTag))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.blue.opacity(0.15)))
                            .foregroundStyle(.blue)
                    }
                }
                Text("\(chrome.s(.augCurrentLabel)): \(suggestion.currentValue)")
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Text("\(chrome.s(.augProposedLabel)): \(suggestion.proposedValue)")
                    .font(.system(.callout, design: .monospaced).bold())
                    .textSelection(.enabled)
                Text(suggestion.rationale)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer()
            Toggle(chrome.s(.augAccept), isOn: acceptanceBinding(suggestion))
                .toggleStyle(.switch)
                .labelsHidden()
                .help("\(chrome.s(.augAcceptHelp)): \(fieldLabel(suggestion.field))")
                .accessibilityLabel("\(chrome.s(.augAccept)) \(fieldLabel(suggestion.field))")
                .accessibilityHint(suggestion.rationale)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.3)))
    }

    private func acceptanceBinding(_ suggestion: FieldSuggestion) -> Binding<Bool> {
        Binding(
            get: { model.isAccepted(suggestion) },
            set: { _ in model.toggleAugmentationSuggestion(suggestion) })
    }

    /// The pass's display name, from the chrome table.
    private func passTag(_ pass: AugmentationPassKind) -> some View {
        let key: AppChromeKey
        switch pass {
        case .fieldExtraction: key = .augPassFieldExtraction
        case .discrepancyCheck: key = .augPassDiscrepancyCheck
        case .missingFieldPrompt: key = .augPassMissingFieldPrompt
        case .prosePolish: key = .augPassProsePolish
        }
        return Text(chrome.s(key))
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
    }

    /// The field's display name — the same labels the editable fields
    /// pane uses, never a second vocabulary.
    private func fieldLabel(_ field: NoteField) -> String {
        let key: AppChromeKey
        switch field {
        case .preopDiagnosis: key = .fieldPreop
        case .postopDiagnosis: key = .fieldPostop
        case .laterality: key = .fieldLaterality
        case .complications: key = .fieldComplications
        case .dressing: key = .fieldDressing
        case .disposition: key = .fieldDisposition
        case .procedureName, .implants, .ebmL, .tourniquetMinutes:
            key = .fieldProcedure
        }
        return chrome.s(key)
    }

    private func warningBanner(_ text: String) -> some View {
        Label {
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.yellow.opacity(0.15)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.yellow.opacity(0.6)))
    }

    /// Mission 3.2: the coding step's own surface opens here — the
    /// workbench sheet carries search, favorites, the visible modifier
    /// logic, and the audited claim-bundle export.
    @State private var showCodingWorkbench = false

    private var codingSection: some View {
        let coding = model.coding
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(chrome.s(.reviewCPTHeading))
                    .font(.headline)
                Spacer()
                Button(chrome.s(.reviewOpenWorkbench)) { showCodingWorkbench = true }
                    .help(chrome.s(.workbenchTitle))
            }
            if coding.suggestions.isEmpty && coding.refusals.isEmpty {
                caption(chrome.s(.reviewNoSuggestions))
            }
            ForEach(coding.suggestions, id: \.rendered) { suggestion in
                suggestionCard(suggestion)
            }
            ForEach(coding.refusals, id: \.self) { refusal in
                warningBanner(refusal)
            }
        }
        .sheet(isPresented: $showCodingWorkbench) {
            CodingWorkbenchView(model: model)
        }
    }
    // MARK: - Safety interlocks (mission 3.3)

    /// The coding-step bilateral confirmation: surfaced exactly when
    /// the case's codes imply bilateral surgery (or a confirmation is
    /// already recorded), rendered from the same SafetyInterlocks
    /// derivation the signing gate enforces. Confirming is an explicit
    /// act — pick a side, press Confirm — and a confirmation that
    /// contradicts the documented laterality shows the wrong-side stop
    /// banner verbatim. The engine's sentences are data here, rendered
    /// as-is like every other refusal.
    @ViewBuilder
    private var interlockSection: some View {
        if let interlock = model.interlockPreview,
           interlock.bilateralImplied || interlock.confirmation != nil {
            VStack(alignment: .leading, spacing: 8) {
                Text(chrome.s(.interlockBilateralHeading))
                    .font(.headline)
                caption(chrome.s(.interlockBilateralNote))
                if let confirmation = interlock.confirmation {
                    HStack {
                        Text("\(chrome.s(.interlockConfirmedPrefix)): \(sideLabel(confirmation.side))")
                            .font(.callout.weight(.semibold))
                        Spacer()
                        Button(chrome.s(.interlockClearConfirmation)) {
                            model.clearLateralityConfirmation()
                        }
                        .help(chrome.s(.interlockClearHelp))
                    }
                } else {
                    Picker(chrome.s(.fieldLaterality), selection: $confirmSide) {
                        Text(chrome.s(.sideLeft)).tag("left")
                        Text(chrome.s(.sideRight)).tag("right")
                        Text(chrome.s(.sideBilateral)).tag("bilateral")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityLabel(chrome.s(.fieldLaterality))
                    HStack {
                        Button(chrome.s(.interlockConfirmSide)) {
                            model.confirmLaterality(confirmSide)
                        }
                        .help(chrome.s(.interlockConfirmSideHelp))
                        Spacer()
                    }
                    caption(chrome.s(.interlockUnconfirmedNote))
                }
                if let refusal = interlock.confirmationRefusal {
                    warningBanner(refusal)
                }
            }
        }
    }

    // MARK: - PS-2 — the discrepancy re-reader (surfaces, never corrects)

    /// The re-reader's surface: one button runs the real deterministic
    /// comparison (dictation vs the note's device fields vs the
    /// registry rows); every outcome renders as selectable text —
    /// mismatch sentences in red, refusals and the clean sentence as
    /// secondary. Zero alerts; nothing is ever auto-corrected.
    @ViewBuilder
    private var devicesRereadSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(chrome.s(.devicesRereadHeading))
                    .font(.headline)
                Spacer()
                Button {
                    devices.runReread(model: model)
                } label: {
                    Label(chrome.s(.devicesRereadButton), systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(chrome.s(.devicesRereadHelp))
            }
            caption(chrome.s(.devicesRereadNote))
            if let reread = devices.reread {
                if let refusal = reread.refusal {
                    Text(refusal)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else if reread.clean {
                    Text(DiscrepancyReReader.cleanSentence)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(reread.sentences, id: \.self) { sentence in
                        Text(sentence)
                            .font(.callout)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// The pending confirmation's picked side (defaults to the side the
    /// codes imply; the surgeon confirms it explicitly or changes it).
    @State private var confirmSide = "bilateral"

    /// A canonical side's display name — the same side vocabulary the
    /// laterality picker uses, never a second one.
    private func sideLabel(_ side: String) -> String {
        switch side {
        case "left": return chrome.s(.sideLeft)
        case "right": return chrome.s(.sideRight)
        default: return chrome.s(.sideBilateral)
        }
    }

    private func suggestionCard(_ suggestion: CPTSuggestion) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(suggestion.rendered)
                    .font(.system(.body, design: .monospaced).bold())
                Text(suggestion.rationale)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle(chrome.s(.reviewApprove), isOn: approvalBinding(suggestion))
                .toggleStyle(.switch)
                .labelsHidden()
                .help("\(chrome.s(.reviewApproveHelp)) \(suggestion.rendered)")
                .accessibilityLabel("\(chrome.s(.reviewApprove)) \(suggestion.rendered)")
                .accessibilityHint(suggestion.rationale)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.3)))
    }

    private func approvalBinding(_ suggestion: CPTSuggestion) -> Binding<Bool> {
        Binding(
            get: { model.isApproved(suggestion) },
            set: { _ in model.toggleApproval(suggestion) })
    }

    /// Live preview of what the note WOULD be — or the refusal that says
    /// why it cannot be. The preview is read from the same engine call the
    /// output step uses, so the two can never disagree.
    private var notePreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.reviewNotePreview))
                .font(.headline)
            if let text = model.notePlainText {
                ScrollView {
                    Text(text)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
            } else if let blocker = model.outputBlocker {
                warningBanner(blocker)
            }
        }
        .padding(16)
    }
    /// PS-1 — the safety gates: VTE risk class and the nicotine healing
    /// conversation, attested by the surgeon, computed by the engine,
    /// recorded as sentences. Plus the local-anesthetic dose tool.
    @ViewBuilder
    private var safetySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundStyle(.teal)
                Text(chrome.s(.safetyTitle))
                    .font(.headline)
                Spacer()
                Button(chrome.s(.safetyDoseTool)) { showingDoseSheet = true }
                    .buttonStyle(.bordered)
            }
            .sheet(isPresented: $showingDoseSheet) {
                LADoseSheet()
                    .environmentObject(chrome)
            }
            if !model.vteFactors.isEmpty {
                Text(VTERiskGate.sentence(score: VTERiskGate.score(model.vteFactors)))
                    .font(.callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(VTERiskGate.Factor.allCases), id: \.id) { factor in
                Toggle(isOn: binding(for: factor)) {
                    Text("\(chrome.s(.safetyVTETogglePrefix)) \(factor.rawValue) (\(factor.points) pt)")
                        .font(.caption)
                }
                .toggleStyle(.checkbox)
            }
            Picker(chrome.s(.safetyNicotineStatus), selection: $model.nicotineStatus) {
                Text(chrome.s(.safetyNicotineNone)).tag(NicotineGate.Status.none)
                Text(chrome.s(.safetyNicotineCurrent)).tag(NicotineGate.Status.current)
                Text(chrome.s(.safetyNicotineCessation)).tag(NicotineGate.Status.recentCessation)
            }
            .frame(width: 280)
            let nicotineSentence = NicotineGate.sentence(procedure: .flapOrGraft, status: model.nicotineStatus)
            if !nicotineSentence.isEmpty {
                Text(nicotineSentence)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func binding(for factor: VTERiskGate.Factor) -> Binding<Bool> {
        Binding(
            get: { model.vteFactors.contains(factor) },
            set: { if $0 { model.vteFactors.insert(factor) } else { model.vteFactors.remove(factor) } })
    }

    /// OpenMed 3 clinical-entity battery (disease/anatomy/chemical):
    /// what the detectors lifted from the dictation, read-only chips
    /// labeled by domain. Candidates for the surgeon's eye — nothing
    /// here enters the note by itself; the deterministic fields above
    /// stay the note's truth.
    @ViewBuilder
    private var clinicalEntitySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "cross.case.fill")
                    .foregroundStyle(.teal)
                Text(chrome.s(.clinicalEntitiesHeading))
                    .font(.headline)
            }
            if model.clinicalEntities.isEmpty {
                Text(chrome.s(.clinicalEntitiesNone))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 6)], spacing: 6) {
                    ForEach(model.clinicalEntities) { entity in
                        Text("\(entity.domain.rawValue.uppercased()) · \(entity.text)")
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                Capsule().fill(
                                    entity.domain == .disease ? Color.teal.opacity(0.14)
                                    : entity.domain == .anatomy ? Color.indigo.opacity(0.14)
                                    : Color.orange.opacity(0.14)))
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }
}
