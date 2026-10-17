// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI
/// The Cases section: the sidebar's front door. Cases grouped by their
/// one-way lifecycle (draft → signed → archived), search across the
/// encrypted store (decrypted in memory, nothing indexed on disk),
/// creation from templates, signing behind the deterministic core's
/// willingness to build the note, archiving, and read-only views of
/// frozen cases. Every refusal the store raises shows here verbatim —
/// the case surface never guesses and never silently resets. PS-5:
/// the pre-op packet command assembles from here, and the list shows
/// each case's follow-up state (show-only).
struct CasesView: View {
    @ObservedObject var model: ScribeModel
    @ObservedObject var cases: CasesController
    @ObservedObject var workspace: WorkspaceController
    @ObservedObject var practice: PracticeSettingsController
    @EnvironmentObject var chrome: ChromeLanguage
    @State private var showPacketSheet = false

    /// The packet command's procedure: the flow's current parse.
    private var packetProcedure: SurgicalProcedure? {
        model.parse?.procedure
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if cases.recoveryFindings { recoveryBanner }
            Divider()
            caseList
        }
        .frame(minWidth: 560, minHeight: 480)
        .inlineNotice(
            title: chrome.s(.dialogCaseStoreRefused),
            message: cases.storeNotice ?? "",
            onDismiss: { cases.clearNotice() })
        .sheet(isPresented: $cases.showNewCaseSheet) {
            NewCaseSheet(cases: cases, workspace: workspace)
        }
        .sheet(isPresented: $showPacketSheet) {
            if let procedure = packetProcedure {
                PreOpPacketSheet(model: model, practice: practice, procedure: procedure)
            }
        }
        .sheet(item: $cases.signTarget) { target in
            SignCaseSheet(cases: cases, target: target)
        }
        .sheet(item: $cases.viewTarget) { record in
            CaseDetailView(record: record, model: model, cases: cases)
        }
        .sheet(item: $cases.historyTarget) { target in
            CaseHistorySheet(cases: cases, target: target)
        }
        .sheet(isPresented: $cases.showPhotoSheet) {
            PhotoCaptureSheet(cases: cases)
        }
        // PS-5 — the show-only follow-up states ride the list: pure
        // display, recomputed from attested facts whenever the list
        // or the attestations change. Nothing fires anywhere.
        .onAppear {
            cases.refreshFollowUp(attestations: model.followUpAttestations)
        }
        .onChange(of: model.followUpAttestations) { _ in
            cases.refreshFollowUp(attestations: model.followUpAttestations)
        }
        .onChange(of: cases.summaries) { _ in
            cases.refreshFollowUp(attestations: model.followUpAttestations)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(chrome.s(.casesTitle))
                    .font(.title2.bold())
                Text(chrome.s(.casesSubtitle))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let id = model.boundCaseID {
                Label(chrome.s(.casesBound), systemImage: "link")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help(chrome.s(.casesBound))
                    .onTapGesture { workspace.select(.scribe) }
            }
            Button {
                cases.showPhotoSheet = true
            } label: {
                Label(chrome.s(.photoCaptureTitle), systemImage: "camera")
            }
            .disabled(cases.storeUnavailable)
            .help(chrome.s(.photoCaptureIntro))
            Button {
                showPacketSheet = true
            } label: {
                Label(chrome.s(.packetCommandTitle), systemImage: "clipboard.and.list.bullet")
            }
            .disabled(packetProcedure == nil)
            .help(chrome.s(.packetCommandTitle))
            Button {
                cases.showNewCaseSheet = true
            } label: {
                Label(chrome.s(.casesNewCase), systemImage: "plus")
            }
            .disabled(cases.storeUnavailable)
            .help(chrome.s(.casesNewCase))
            TextField(chrome.s(.casesSearchPlaceholder), text: $cases.searchQuery)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .help(chrome.s(.casesSearchPlaceholder))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// Crash-recovery findings, shown until cleared — the G6 story on
    /// screen: what was recovered, what was quarantined, never hidden.
    @ViewBuilder
    private var recoveryBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(chrome.s(.recoveryHeading), systemImage: "checkmark.shield")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.orange)
                Spacer()
                Button(chrome.s(.recoveryDismiss)) { cases.clearRecoveryNotes() }
                    .font(.caption)
            }
            ForEach(cases.recoveryLines, id: \.self) { note in
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.08))
    }

    private var caseList: some View {
        Group {
            if cases.storeUnavailable {
                VStack(spacing: 10) {
                    Label(chrome.s(.storeUnavailableTitle), systemImage: "lock.shield")
                        .font(.headline)
                    Text(chrome.s(.storeUnavailableBody))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if cases.summaries.isEmpty {
                VStack(spacing: 8) {
                    Text(cases.searchQuery.isEmpty ? chrome.s(.casesEmpty) : chrome.s(.casesNoMatch))
                        .foregroundStyle(.secondary)
                    if cases.searchQuery.isEmpty {
                        Button(chrome.s(.casesCreateFirst)) { cases.showNewCaseSheet = true }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(CaseStatus.allCases, id: \.self) { status in
                        let rows = cases.summaries.filter { $0.status == status }
                        if !rows.isEmpty {
                            Section(statusTitle(status)) {
                                ForEach(rows) { summary in
                                    CaseRow(
                                        summary: summary,
                                        isCurrent: model.boundCaseID == summary.id,
                                        followUpHeadline: cases.followUpHeadlines[summary.id] ?? nil)
                                        .environmentObject(cases)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func statusTitle(_ status: CaseStatus) -> String {
        switch status {
        case .draft: return chrome.s(.statusDraft)
        case .signed: return chrome.s(.statusSigned)
        case .archived: return chrome.s(.statusArchived)
        }
    }
}

/// One case row: title, age, and the actions its status allows. Drafts
/// open into the scribe and can be signed; signed cases can be viewed
/// and archived; archived cases are read-only history.
private struct CaseRow: View {
    @EnvironmentObject var workspace: WorkspaceController
    let summary: CaseSummary
    let isCurrent: Bool
    /// PS-5 — the show-only follow-up headline (nil: nothing due or
    /// overdue, or no schedule for the case's procedure).
    let followUpHeadline: TouchpointState?
    @EnvironmentObject var cases: CasesController
    @EnvironmentObject var chrome: ChromeLanguage

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: statusIcon)
                .foregroundStyle(statusColor)
                .help(statusTitle(summary.status))
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.title)
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                Text(summary.updatedAt, style: .date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if isCurrent {
                Image(systemName: "pencil.and.list.clipboard")
                    .foregroundStyle(.tint)
                    .help(chrome.s(.casesBound))
            }
            if let headline = followUpHeadline {
                // Show-only state chip: overdue is a state, never an
                // alarm — nothing fires, nothing schedules itself.
                Label(headline == .overdue ? chrome.s(.followUpOverdueChip) : chrome.s(.followUpDueChip),
                      systemImage: headline == .overdue ? "clock.badge.exclamationmark" : "clock.badge.checkmark")
                    .font(.caption)
                    .foregroundStyle(headline == .overdue ? .orange : .blue)
                    .help(chrome.s(.followUpShowOnlyNote))
            }
            Spacer()
            Button(chrome.s(.actionHistory)) { cases.historyTarget = summary }
                .help(chrome.s(.actionHistory))
            switch summary.status {
            case .draft:
                Button(chrome.s(.actionOpenInScribe)) {
                    cases.openInScribe(summary)
                    if !cases.storeUnavailable { workspace.select(.scribe) }
                }
                    .help(chrome.s(.actionOpenInScribe))
                    .disabled(cases.storeUnavailable)
                Button(chrome.s(.actionSign)) { cases.signTarget = summary }
                    .help(chrome.s(.actionSign))
                    .disabled(cases.storeUnavailable)
            case .signed:
                Button(chrome.s(.actionView)) { showDetail(summary) }
                    .help(chrome.s(.actionView))
                Button(chrome.s(.actionArchive)) { cases.archive(summary) }
                    .help(chrome.s(.actionArchive))
            case .archived:
                Button(chrome.s(.actionView)) { showDetail(summary) }
                    .help(chrome.s(.actionView))
            }
        }
        .padding(.vertical, 2)
    }

    private func showDetail(_ summary: CaseSummary) {
        // Decrypt through the controller so refusals surface.
        cases.openDetail(summary)
    }

    private func statusTitle(_ status: CaseStatus) -> String {
        switch status {
        case .draft: return chrome.s(.statusDraft)
        case .signed: return chrome.s(.statusSigned)
        case .archived: return chrome.s(.statusArchived)
        }
    }

    private var statusIcon: String {
        switch summary.status {
        case .draft: return "doc.text"
        case .signed: return "checkmark.seal"
        case .archived: return "archivebox"
        }
    }

    private var statusColor: Color {
        switch summary.status {
        case .draft: return .secondary
        case .signed: return .green
        case .archived: return .orange
        }
    }
}

/// New case sheet: title, optional template seed, create → scribe.
private struct NewCaseSheet: View {
    @ObservedObject var cases: CasesController
    @ObservedObject var workspace: WorkspaceController
    @EnvironmentObject var chrome: ChromeLanguage
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var templateID = BuiltinCaseTemplates.all.first?.id ?? ""

    private var selectedTemplate: CaseTemplate? {
        cases.templates.first { $0.id == templateID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(chrome.s(.newCaseTitle))
                .font(.title2.bold())
            TextField(chrome.s(.newCaseTitlePlaceholder), text: $title)
                .textFieldStyle(.roundedBorder)
            Picker(chrome.s(.newCaseStartFrom), selection: $templateID) {
                ForEach(cases.templates) { template in
                    Text(template.name).tag(template.id)
                }
            }
            if let skeleton = selectedTemplate?.skeleton, !skeleton.isEmpty {
                Text(chrome.s(.newCaseTemplatePreview))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView {
                    Text(skeleton)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
                }
                .frame(maxHeight: 120)
            }
            Text(chrome.s(.newCaseCaption))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(chrome.s(.cancel)) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(chrome.s(.newCaseCreate)) {
                    cases.createCase(title: title, template: selectedTemplate)
                    dismiss()
                    workspace.select(.scribe)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || cases.storeUnavailable)
            }
        }
        .padding(16)
        .frame(width: 480, height: 360)
    }
}

/// The sign sheet: the surgeon's name and the never-events walkthrough,
/// over the case the deterministic core is willing to freeze. The
/// checklist is the store's own derivation (SafetyInterlocks through
/// the record's dictation); every item must be reviewed — an unchecked
/// never-event, an unconfirmed bilateral case, or a wrong-side
/// confirmation refuses the signature with the core's sentence,
/// rendered verbatim right here in the sheet. Nothing auto-confirms.
private struct SignCaseSheet: View {
    @ObservedObject var cases: CasesController
    let target: CaseSummary
    @EnvironmentObject var chrome: ChromeLanguage
    @Environment(\.dismiss) private var dismiss
    @State private var surgeon = ""
    /// The store's interlock derivation for this case (checklist,
    /// bilateral implication, recorded confirmation), loaded on appear.
    @State private var interlock: SigningPreview?
    /// The never-events the surgeon has reviewed, by stable catalog id.
    @State private var checked: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(chrome.s(.signTitle))
                .font(.title2.bold())
            Text("“\(target.title)” \(chrome.s(.signBody))")
                .font(.callout)
            TextField(chrome.s(.signSurgeonField), text: $surgeon)
                .textFieldStyle(.roundedBorder)
            Text(chrome.s(.signCaption))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let blocker = cases.gateBlockerNotice {
                // Wave-2 review (F1): the gate's refusal sentences on
                // the sign seam — verbatim data, like engine refusals.
                Text(blocker)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            checklistSection
            if let notice = cases.storeNotice {
                Label {
                    Text(notice)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                } icon: {
                    Image(systemName: "exclamationmark.octagon.fill")
                        .foregroundStyle(.orange)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.yellow.opacity(0.15)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.yellow.opacity(0.6)))
            }
            HStack {
                Spacer()
                Button(chrome.s(.cancel)) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(chrome.s(.signButton)) {
                    cases.sign(surgeon: surgeon, walkthrough: InterlockWalkthrough(
                        lateralityConfirmation: interlock?.confirmation,
                        checkedNeverEventIDs: checked.sorted()))
                    if cases.storeNotice == nil && cases.gateBlockerNotice == nil { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(surgeon.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 460)
        .onAppear { interlock = cases.signingInterlock(for: target) }
    }

    /// The never-events walk: each event's sentence (the core's clinical
    /// vocabulary, rendered verbatim as data) beside its Reviewed
    /// toggle. When the case implies bilateral surgery, the coding-step
    /// confirmation's state rides along — confirmed side or the
    /// unconfirmed warning — with the wrong-side stop surfaced verbatim
    /// when a recorded confirmation contradicts the note.
    @ViewBuilder
    private var checklistSection: some View {
        if let interlock, let name = interlock.procedureName {
            VStack(alignment: .leading, spacing: 8) {
                Text(chrome.s(.interlockChecklistHeading) + " — " + name)
                    .font(.headline)
                captionText(chrome.s(.interlockChecklistNote))
                ForEach(interlock.events) { event in
                    HStack(alignment: .top, spacing: 8) {
                        Text(event.sentence)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Toggle(chrome.s(.interlockChecklistToggle), isOn: checkedBinding(event.id))
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .help("\(chrome.s(.interlockChecklistToggleHelp)): \(event.sentence)")
                            .accessibilityLabel("\(chrome.s(.interlockChecklistToggle)): \(event.sentence)")
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                }
                if interlock.bilateralImplied {
                    if let confirmation = interlock.confirmation {
                        Text("\(chrome.s(.interlockConfirmedPrefix)): \(sideLabel(confirmation.side))")
                            .font(.callout.weight(.semibold))
                    } else {
                        captionText(chrome.s(.interlockUnconfirmedNote))
                    }
                    if let refusal = interlock.confirmationRefusal {
                        captionText(refusal)
                    }
                }
            }
        }
    }

    private func checkedBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { checked.contains(id) },
            set: { isOn in
                if isOn { checked.insert(id) } else { checked.remove(id) }
            })
    }

    private func captionText(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A canonical side's display name — the side vocabulary the review
    /// screen uses, never a second one.
    private func sideLabel(_ side: String) -> String {
        switch side {
        case "left": return chrome.s(.sideLeft)
        case "right": return chrome.s(.sideRight)
        default: return chrome.s(.sideBilateral)
        }
    }
}

/// Read-only view of a frozen or draft case: dictation, signed note when
/// present, and the signature line with its hash.
private extension CaseDetailView {
    func statusTitle(_ status: CaseStatus) -> String {
        switch status {
        case .draft: return chrome.s(.statusDraft)
        case .signed: return chrome.s(.statusSigned)
        case .archived: return chrome.s(.statusArchived)
        }
    }
}

private struct CaseDetailView: View {
    let record: CaseRecord
    @ObservedObject var model: ScribeModel
    @ObservedObject var cases: CasesController
    @EnvironmentObject var chrome: ChromeLanguage
    @Environment(\.dismiss) private var dismiss

    /// The case's follow-up schedule: re-derived from the stored
    /// dictation through the real engine; nil when the case's
    /// procedure carries no schedule (or the case is a draft).
    private var scheduleResult: Result<FollowUpSchedule, String> {
        guard let surgeryDate = record.signedAt,
              let procedureID = ScribeEngine.begin(dictation: record.dictation).procedure?.id else {
            return .failure("none")
        }
        return FollowUpGuardian.schedule(procedureID: procedureID)
    }

    private var surgeryDate: Date? { record.signedAt }

    private func attestations() -> [TouchpointKind: Date] {
        model.followUpAttestations[record.id] ?? [:]
    }

    private func touchpointState(_ touchpoint: Touchpoint) -> TouchpointState? {
        guard let surgeryDate else { return nil }
        return FollowUpGuardian.state(of: touchpoint, surgeryDate: surgeryDate,
                                      attestedAt: attestations()[touchpoint.kind],
                                      now: Date())
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.title).font(.title2.bold())
                    Text(statusTitle(record.status))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(record.status == .signed ? .green : record.status == .archived ? .orange : .secondary)
                        .textCase(.uppercase)
                }
                Spacer()
                Button(chrome.s(.close)) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    section(chrome.s(.detailDictation), record.dictation)
                    if let note = record.signedNote {
                        section(chrome.s(.detailSignedNote), note)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(chrome.s(.detailSignature)).font(.headline)
                            Text("\(chrome.s(.detailSignedBy)) \(record.signedBy ?? "—") · \(record.signedAt ?? record.updatedAt, style: .date)")
                                .font(.callout)
                            if let hash = record.contentHash {
                                Text("\(chrome.s(.detailContentHash)) \(hash.prefix(16))…")
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.06)))
                    }
                    followUpSection
                }
                .padding(16)
            }
        }
        .frame(minWidth: 520, idealWidth: 620, minHeight: 420, idealHeight: 520)
    }

    /// PS-5 — the post-op guardian surface: touchpoints with their
    /// show-only states, the drain trigger, the photo-diary prompt,
    /// and the red-flag ESCALATION PROMPTS the surgeon records
    /// discussing. Show-only: nothing schedules itself here, and no
    /// prompt claims a diagnosis or reaches a patient.
    @ViewBuilder
    private var followUpSection: some View {
        switch scheduleResult {
        case .failure:
            Text(chrome.s(.followUpNoSchedule))
                .font(.callout)
                .foregroundStyle(.secondary)
        case .success(let schedule):
            VStack(alignment: .leading, spacing: 8) {
                Text(chrome.s(.followUpHeading)).font(.headline)
                Text(chrome.s(.followUpShowOnlyNote))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                ForEach(schedule.touchpoints, id: \.kind) { touchpoint in
                    followUpRow(schedule: schedule, touchpoint: touchpoint)
                }
                if let drain = schedule.drainRemovalTrigger {
                    Text(chrome.s(.followUpDrainHeading)).font(.headline)
                    Text(drain)
                        .font(.callout)
                        .textSelection(.enabled)
                }
                if let prompt = schedule.touchpoints.first?.photoPrompt {
                    Text(chrome.s(.followUpPhotoHeading)).font(.headline)
                    Text(prompt.prompt)
                        .font(.callout)
                        .textSelection(.enabled)
                }
                Text(chrome.s(.followUpEscalationHeading)).font(.headline)
                ForEach(schedule.escalationPrompts) { escalation in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(escalation.title).font(.callout.weight(.semibold))
                        ForEach(escalation.redFlagLines, id: \.self) { line in
                            Text(line).font(.callout).textSelection(.enabled)
                        }
                        Text(escalation.discussionPrompt)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.blue.opacity(0.05)))
        }
    }

    private func followUpRow(schedule: FollowUpSchedule, touchpoint: Touchpoint) -> some View {
        HStack(spacing: 10) {
            Text(touchpointTitle(touchpoint.kind)).font(.callout.weight(.semibold))
            if let state = touchpointState(touchpoint) {
                Label(stateTitle(state), systemImage: stateIcon(state))
                    .font(.caption)
                    .foregroundStyle(stateColor(state))
            }
            Spacer()
            Button(chrome.s(.followUpRecordButton)) {
                if case .success(let schedule) = scheduleResult {
                    model.attestTouchpoint(caseID: record.id,
                                           procedureID: schedule.procedureID,
                                           kind: touchpoint.kind)
                }
            }
            .disabled(attestations()[touchpoint.kind] != nil)
            .help(chrome.s(.followUpRecordButton))
        }
    }

    private func touchpointTitle(_ kind: TouchpointKind) -> String {
        switch kind {
        case .day1: return chrome.s(.followUpTouchpointDay1)
        case .week1: return chrome.s(.followUpTouchpointWeek1)
        case .week6: return chrome.s(.followUpTouchpointWeek6)
        }
    }

    private func stateTitle(_ state: TouchpointState) -> String {
        switch state {
        case .upcoming: return chrome.s(.followUpStateUpcoming)
        case .due: return chrome.s(.followUpStateDue)
        case .overdue: return chrome.s(.followUpStateOverdue)
        case .attested: return chrome.s(.followUpStateAttested)
        }
    }

    private func stateIcon(_ state: TouchpointState) -> String {
        switch state {
        case .upcoming: return "clock"
        case .due: return "clock.badge.checkmark"
        case .overdue: return "clock.badge.exclamationmark"
        case .attested: return "checkmark.circle.fill"
        }
    }

    private func stateColor(_ state: TouchpointState) -> Color {
        switch state {
        case .upcoming: return .secondary
        case .due: return .blue
        case .overdue: return .orange
        case .attested: return .green
        }
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(body)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        }
    }
}

/// The version timeline: every autosave, manual save, restore, and the
/// signature — metadata in the list, content in the preview, restore
/// only for drafts (frozen cases refuse, like every mutation).
private struct CaseHistorySheet: View {
    @ObservedObject var cases: CasesController
    let target: CaseSummary
    @EnvironmentObject var chrome: ChromeLanguage
    @Environment(\.dismiss) private var dismiss
    @State private var versions: [CaseVersionSummary] = []
    @State private var selectedSequence: Int?
    @State private var preview: CaseVersion?

    private var isDraft: Bool { target.status == .draft }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(chrome.s(.historyTitle))
                        .font(.title2.bold())
                    Text("“\(target.title)” — \(chrome.s(.historyCaption))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(chrome.s(.close)) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
            Divider()
            HSplitView {
                List(selection: Binding(
                    get: { selectedSequence },
                    set: { select($0) })) {
                    ForEach(versions.reversed()) { version in
                        versionRow(version)
                            .tag(version.sequence)
                    }
                }
                .frame(minWidth: 260, idealWidth: 300)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if let preview {
                            Text(labelFor(preview.why)).font(.headline)
                            Text(preview.savedAt, style: .time)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(preview.dictation)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                            if !preview.approvedCodeRenderings.isEmpty {
                                Text(preview.approvedCodeRenderings.joined(separator: ", "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text(chrome.s(.historySelectHint))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(16)
                }
                .frame(minWidth: 300)
            }
            Divider()
            HStack {
                Text("\(versions.count) \(chrome.s(.historyVersionsSuffix))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(chrome.s(.historyRestore)) {
                    if let sequence = selectedSequence {
                        cases.restoreVersion(summary: target, sequence: sequence)
                        if cases.storeNotice == nil { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedSequence == nil || !isDraft)
                .help(isDraft ? chrome.s(.historyRestore) : chrome.s(.historyRestoreFrozenHelp))
            }
            .padding(12)
        }
        .frame(minWidth: 680, idealWidth: 800, minHeight: 420, idealHeight: 520)
        .onAppear { versions = cases.versions(of: target) }
    }

    private func select(_ sequence: Int?) {
        selectedSequence = sequence
        guard let sequence else {
            preview = nil
            return
        }
        preview = cases.readVersion(summary: target, sequence: sequence)
    }

    private func versionRow(_ version: CaseVersionSummary) -> some View {
        HStack(spacing: 8) {
            Image(systemName: iconFor(version.why))
                .foregroundStyle(colorFor(version.why))
            VStack(alignment: .leading, spacing: 1) {
                Text(labelFor(version.why)).font(.callout.weight(.medium))
                Text("\(version.savedAt, style: .time) · \(version.characterCount) \(chrome.s(.historyCharacters)) · v\(version.sequence)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }

    private func labelFor(_ why: CaseVersionWhy) -> String {
        switch why {
        case .created: return chrome.s(.whyCreated)
        case .autosave: return chrome.s(.whyAutosave)
        case .manual: return chrome.s(.whyManual)
        case .restore: return chrome.s(.whyRestore)
        case .sign: return chrome.s(.whySign)
        }
    }

    private func iconFor(_ why: CaseVersionWhy) -> String {
        switch why {
        case .created: return "sparkles"
        case .autosave: return "arrow.triangle.2.circlepath"
        case .manual: return "square.and.arrow.down"
        case .restore: return "arrow.uturn.backward.circle"
        case .sign: return "checkmark.seal"
        }
    }

    private func colorFor(_ why: CaseVersionWhy) -> Color {
        switch why {
        case .created: return .secondary
        case .autosave: return .secondary
        case .manual: return .blue
        case .restore: return .orange
        case .sign: return .green
        }
    }
}

extension CaseRecord: Identifiable {}
