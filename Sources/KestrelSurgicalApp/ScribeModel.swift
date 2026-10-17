// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Combine
import Foundation
import MedKitNER
import SurgeonKit
import SwiftUI

/// The app's entire mutable state: the current step, the raw dictation, the
/// live parse, and the codes the surgeon approved. Every transition funnels
/// through ScribeEngine — this class holds and forwards, never decides, so
/// the check-gated core stays the single source of truth. ObservableObject
/// (not @Observable) because the product targets macOS 13.
@MainActor
final class ScribeModel: ObservableObject {
    @Published var step: ScribeStep = .dictate
    @Published var dictation = ""

    /// Set by `beginReview`; nil means the dictate step has not parsed yet.
    @Published private(set) var parse: ScribeParse?

    /// OpenMed 3 clinical-entity battery (disease/anatomy/chemical):
    /// model-detected candidates for review, refreshed with every fresh
    /// parse. Candidates only — nothing enters the note without the
    /// surgeon's act. When the battery's artifacts are absent or fail
    /// their checksums, this stays empty and the deterministic pipeline
    /// is the whole truth (capability degrades, never correctness).
    @Published private(set) var clinicalEntities: [ClinicalEntityCandidate] = []

    /// PS-1 safety attestations — the surgeon-owned state the gates
    /// compute from. Owned HERE (not view @State) so attestations
    /// survive view remounts and ride the case lifecycle: reset with a
    /// case open, rendered by the review's safety section, and their
    /// sentences are the note's recorded conversation.
    @Published var vteFactors: Set<VTERiskGate.Factor> = []
    @Published var nicotineStatus: NicotineGate.Status = .none

    /// Codes approved on the review screen. Kept a subset of the codes the
    /// current parse still suggests, so an approval always names a code the
    /// core actually stands behind.
    @Published private(set) var approvedCodes: [CPTSuggestion] = []
    /// Mission 3.3 — the coding-step laterality confirmation. Explicit
    /// and never inferred: it exists only because the surgeon recorded
    /// it (left/right/bilateral) against a case whose codes imply
    /// bilateral surgery, and it rides the bound draft into the signing
    /// walkthrough. A fresh parse or case open starts clean.
    @Published private(set) var lateralityConfirmation: LateralityConfirmation?

    // MARK: - Safety interlocks (mission 3.3)

    /// The interlock state the coding section renders: the derived
    /// procedure's never-events, whether bilateral is implied, the
    /// documented side, and the recorded confirmation with its current
    /// finding. Derived through SafetyInterlocks — the same functions
    /// the store's signing gate runs, so the surface can never disagree
    /// with the gate.
    var interlockPreview: SigningPreview? {
        guard let parse else { return nil }
        let renderings = coding.suggestions.map(\.rendered)
            + approvedCodes.map(\.rendered)
        return SafetyInterlocks.signingPreview(
            parse: parse,
            codeRenderings: renderings,
            confirmation: lateralityConfirmation)
    }

    /// Record the explicit left/right/bilateral confirmation at the
    /// coding step. An invalid side is not a side — ignored, never
    /// guessed into one of the three.
    func confirmLaterality(_ side: String) {
        let trimmed = side.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard ["left", "right", "bilateral"].contains(trimmed) else { return }
        lateralityConfirmation = LateralityConfirmation(
            side: trimmed, surgeon: acceptingSurgeon, at: Date())
    }

    /// Remove the recorded confirmation (the stale-confirmation rule:
    /// a case that no longer implies bilateral must not carry one into
    /// its signing walkthrough).
    func clearLateralityConfirmation() {
        lateralityConfirmation = nil
    }

    // MARK: - Coding workbench (mission 3.2)

    /// The surgeon's favorite coding rows — catalog procedure ids ONLY
    /// (the no-PHI invariant CodingFavoritesStore pins), persisted on
    /// this Mac the moment they change. Loaded once at init; every
    /// toggle re-reads the store so the sheet and the picker can never
    /// disagree with what is on disk.
    @Published private(set) var favoriteProcedureIDs: Set<String> =
        CodingFavoritesStore.favorites(defaults: .standard)

    /// Favorite or unfavorite one catalog row. Catalog identifiers only
    /// — the toggle is offered on catalog rows, so nothing else ever
    /// reaches the store through the app.
    func toggleFavorite(procedureID: String) {
        _ = CodingFavoritesStore.toggle(procedureID, defaults: .standard)
        favoriteProcedureIDs = CodingFavoritesStore.favorites(defaults: .standard)
    }

    /// The named warnings at the coding step — bilateral, bundling, and
    /// the engine's refusals, every sentence a byte-slice of the core's
    /// own output (CodingWorkbenchWarnings derives; this renders).
    var codingWarnings: [CodingWarning] {
        let coding = coding
        return CodingWorkbenchWarnings.warnings(
            suggestions: coding.suggestions, refusals: coding.refusals)
    }

    /// Workbench search over the derivation's own catalog (built-ins
    /// plus active customs), favorites first. The logic is the core's;
    /// the sheet only renders what this returns.
    func workbenchSearch(_ query: String) -> [CodingSearchResult] {
        CodingWorkbench.search(query: query, favorites: favoriteProcedureIDs,
                               catalog: procedureCatalog)
    }

    // MARK: - Plastic coding (PS-4)

    /// The plastic engine's last derivation — suggestions (each
    /// carrying its rule sentence) and named refusals. Nil until the
    /// surgeon runs the plastic section; the sheet renders it, the
    /// engine owns every rule in it.
    @Published private(set) var plasticCoding: PlasticCodingOutcome?

    /// Run the deterministic plastic engine over the documented facts
    /// the sheet collected (defect size as text — unparseable text is
    /// an unmeasured defect, and the engine's missing-measurement
    /// refusal says so by name). The model forwards; it never derives.
    func runPlasticCoding(shape: PlasticShapeKind,
                          defectSizeText: String,
                          siteText: String,
                          laterality: String?,
                          session: PlasticSessionKind,
                          repairMethod: PlasticRepairMethod?) {
        let size = Double(defectSizeText.trimmingCharacters(in: .whitespacesAndNewlines))
        plasticCoding = PlasticCoding.suggest([
            PlasticCodingInput(shape: shape,
                               defectSizeCM2: size,
                               siteText: siteText,
                               laterality: laterality,
                               session: session,
                               repairMethod: repairMethod),
        ])
    }
    /// The mission-2.1 derivation record: every stage of the current
    /// note's derivation — parse, note build, code suggest, comms —
    /// runs through the ONE pipeline entry point (`AgentPipeline.run`)
    /// and lands here with its replay log and per-field provenance.
    /// The model holds and forwards; the pipeline decides.
    @Published private(set) var pipelineOutput: PipelineOutput?

    /// Review-screen edits since the current parse began, in
    /// application order — attempted AND rejected: the engine's
    /// refusals are part of the derivation, and the pipeline's replay
    /// reproduces them.
    private var editsSinceParse: [ScribeEdit] = []

    /// The language the comms stage renders (the comms surface binds
    /// this; changing it re-runs the derivation — deterministic,
    /// never a guess).
    @Published var commsLanguage: CommsLanguage = .en {
        didSet { if parse != nil { rerunPipeline() } }
    }

    /// The on-device dictation engine. The model never decides readiness —
    /// every verdict arrives from SurgeonKit's DictationAvailability via
    /// the controller; this model only forwards text and state.
    let dictationController = DictationController()

    private var dictationCancellables: Set<AnyCancellable> = []

    /// The dictation text captured when recording began. Live partials
    /// rewrite only what came after it, so the transcript can update in
    /// place without ever duplicating committed text.
    private var recordingBase: String?

    /// Mission 2.6 — the operator-owned NER artifact controller. The
    /// model holds and forwards (nested ObservableObject, forwarded
    /// below like the dictation controller); the link layer decides.
    let nerModel = NERModelController()

    private var nerCancellable: AnyCancellable?

    /// Mission 2.3 — the quarantined augmentation controller (the
    /// review surface's "Get AI Suggestions" runs the four typed
    /// passes through it). Same forwarding pattern; acceptance and its
    /// override trail live HERE, in the model.
    let augmentation = AugmentationController()

    private var augmentationCancellable: AnyCancellable?
    private var augmentationReportCancellable: AnyCancellable?

    /// Mission 3.1 — the practice procedure library (the sealed store's
    /// controller, shared with Settings ▸ Procedures). The derivation
    /// consumes its active customs exactly like built-ins through the
    /// catalog; deprecated customs never reach a new derivation.
    let procedures: ProcedureLibraryController?

    /// The catalog the current derivation resolves procedures against
    /// (built-ins + active customs). Published so the review picker and
    /// banners re-render the moment the practice library changes.
    @Published private(set) var procedureCatalog: ProcedureCatalog = .standard

    private var proceduresCancellable: AnyCancellable?

    /// Mission 4.1 — the practice roster's names, live from the
    /// practice settings controller: every augmented teaching surface
    /// (teaching copy, its grade, its release gate, the exports) passes
    /// these to the engine's `knownNames` seam, so a rostered surgeon's
    /// name is scrubbed. The default empty closure is exactly today's
    /// bytes — the roster only widens de-ID coverage.
    let practiceRosterNames: () -> Set<String>

    init(procedures: ProcedureLibraryController? = nil,
         practiceRosterNames: @escaping () -> Set<String> = { [] }) {
        self.procedures = procedures
        self.practiceRosterNames = practiceRosterNames
        // every change): a procedure added or deprecated in Settings
        // reaches the very next derivation and picker render.
        if let procedures {
            procedureCatalog = procedures.catalog
            proceduresCancellable = procedures.$catalog
                .sink { [weak self] catalog in
                    self?.procedureCatalog = catalog
                    self?.objectWillChange.send()
                }
        }
        // Live partial results stream into the dictation field while
        // recording; controller changes re-render the views that show
        // dictation state (nested ObservableObject, forwarded).
        dictationController.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &dictationCancellables)
        // NER artifact state changes (probe/load landing) re-render the
        // surfaces that show it — same forwarding pattern.
        nerCancellable = nerModel.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
        // Augmentation report/phase changes re-render the quarantined
        // suggestions section the same way.
        augmentationCancellable = augmentation.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
        // Wave-2 review (F2): every report the controller lands routes
        // through the check-gated acceptance session — a re-review
        // REPLACES the report the acceptances were made against, and
        // orphaned acceptances surface (never re-keyed, never silent).
        augmentationReportCancellable = augmentation.$report
            .dropFirst()
            .sink { [weak self] report in self?.augmentationReportLanded(report) }
        dictationController.$transcript
            .sink { [weak self] partial in self?.liveTranscriptArrived(partial) }
            .store(in: &dictationCancellables)
    }

    // MARK: - Dictate step

    var hasDictation: Bool {
        !dictation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Voice dictation

    /// The microphone toggle's single entry point.
    func toggleDictation() {
        if dictationController.isRecording {
            stopDictation()
        } else {
            Task { await startDictation() }
        }
    }

    /// The pause control's single entry point — suspend or continue the
    /// running session; the controller owns the state machine.
    func pauseOrResumeDictation() {
        if dictationController.isPaused {
            dictationController.resumeRecording()
        } else {
            dictationController.pauseRecording()
        }
    }

    private func startDictation() async {
        recordingBase = dictation
        await dictationController.start()
        if !dictationController.isRecording {
            // Refused before the mic ever opened; nothing live to commit.
            recordingBase = nil
        }
    }

    private func stopDictation() {
        guard dictationController.isRecording else { return }
        dictationController.stop()
        // Roll the live partial back to where recording began, then commit
        // the final transcript in one step: the editor shows the final
        // text exactly once, never partial-plus-final.
        if let base = recordingBase {
            dictation = base
        }
        appendDictation(applyVoiceCommands(to: dictationController.transcript).text)
        recordingBase = nil
    }

    /// The command boundary: every recognized transcript — live partial
    /// and final commit — passes through SurgeonKit's processor before
    /// it can reach the dictation field. Voice commands act (punctuation,
    /// paragraph breaks, stop) and never survive as literal text.
    private func applyVoiceCommands(to raw: String) -> SpeechCommandOutcome {
        SpeechCommandProcessor.process(raw)
    }

    /// Append finalized dictated text into the dictation field. Text in,
    /// text held — parsing still happens only when the surgeon advances
    /// (ScribeEngine.begin, on demand); no parsing logic lives here.
    func appendDictation(_ text: String) {
        let piece = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !piece.isEmpty else { return }
        if hasDictation, !dictation.hasSuffix(" "), !dictation.hasSuffix("\n") {
            dictation += " "
        }
        dictation += piece
    }

    /// Live partials rewrite only the segment recorded this session —
    /// already command-processed, so the surgeon watches punctuation
    /// appear as it is spoken, never the command words.
    private func liveTranscriptArrived(_ partial: String) {
        guard dictationController.isRecording, let base = recordingBase else { return }
        let outcome = applyVoiceCommands(to: partial)
        var joined = base
        if !outcome.text.isEmpty {
            if !joined.isEmpty, !joined.hasSuffix(" "), !joined.hasSuffix("\n") {
                joined += " "
            }
            joined += outcome.text
        }
        if joined != dictation {
            dictation = joined
        }
        if outcome.stopRequested {
            // "Stop dictation" acts, never transcribes: finalize now,
            // with the phrase absent from the committed text.
            stopDictation()
        }
    }

    /// Live library match for the indicator under the editor. Pure and
    /// cheap: the same matcher `begin` uses, so the indicator can never
    /// disagree with the parse that follows.
    var liveProcedureName: String? {
        DictationParser.matchProcedure(dictation)?.name
    }

    func loadSample() {
        dictation = SampleDictation.verbose
    }

    /// Load one of the bundled synthetic demo cases into the dictation
    /// field. Pure data placement — parsing still happens only when the
    /// surgeon advances.
    func loadDemo(_ demo: DemoCase) {
        dictation = demo.dictation
    }

    /// The case-store case this scribe session is bound to (nil = the
    /// free scribe). The id is the only thing held here — content lives
    /// in the model's own fields and persists only through the encrypted
    /// case store, when the surgeon saves.
    @Published private(set) var boundCaseID: String?
    /// One structural undo state: everything a review-screen action can
    /// change. Dictation text itself undoes natively in the editor;
    /// this stack carries the app-level changes (edits, approvals,
    /// version restores).
    struct ScribeUndoState: Equatable {
        var dictation: String
        var parse: ScribeParse?
        var approvedCodes: [CPTSuggestion]
        /// Wave-2 review (F3): the augmentation acceptance state rides
        /// the undo timeline — ⌘Z restores an acceptance a re-review
        /// or an edit dropped, never loses it silently.
        var acceptedAugmentationIDs: Set<String> = []
        var augmentationOverrides: [PipelineOverride] = []
    }

    /// The structural undo/redo timeline (SurgeonKit's check-gated
    /// stack; this model drives it).
    @Published private(set) var history = ScribeHistory<ScribeUndoState>()

    /// The window's undo manager, handed over by the workspace view —
    /// structural undo rides the SAME ⌘Z/⌘⇧Z and Edit menu the text
    /// fields use, one timeline per window, standard macOS behavior.
    private var undoManager: UndoManager?

    func setUndoManager(_ manager: UndoManager?) {
        undoManager = manager
    }

    /// Record the present as an undo point after a structural change.
    /// A push that changes nothing is a no-op — the redo tail survives.
    private func pushUndoState() {
        let state = ScribeUndoState(dictation: dictation, parse: parse, approvedCodes: approvedCodes,
                                    acceptedAugmentationIDs: acceptedAugmentationIDs,
                                    augmentationOverrides: augmentationOverrides)
        guard history.push(state) else { return }
        if let manager = undoManager {
            manager.registerUndo(withTarget: self) { model in
                model.stepHistory(.undo, manager)
            }
        }
    }

    /// One step across the timeline. On macOS there is no
    /// registerRedo — registering an undo WHILE performing one becomes
    /// the redo automatically, which is exactly the bridge this stack
    /// needs: each step registers its inverse.
    private enum HistoryDirection {
        case undo
        case redo
    }

    private func stepHistory(_ direction: HistoryDirection, _ manager: UndoManager) {
        let state: ScribeUndoState?
        switch direction {
        case .undo: state = history.undo()
        case .redo: state = history.redo()
        }
        guard let state else { return }
        dictation = state.dictation
        approvedCodes = state.approvedCodes
        // Wave-2 review (F3): the acceptance state restores WITH the
        // review state — the session re-derives its accepted set from
        // the override records the undo snapshot carried.
        augmentationSession.restore(ids: state.acceptedAugmentationIDs,
                                    overrides: state.augmentationOverrides)
        syncAugmentationState()
        parse = state.parse
        // The restored review state seeds the derivation (the edit
        // fold cannot reproduce an undo), and the pipeline re-runs so
        // the derivation accessors read the restored truth.
        if let restored = state.parse {
            restoredParseSeed = restored
            rerunPipeline()
        } else {
            restoredParseSeed = nil
            pipelineOutput = nil
        }
        manager.registerUndo(withTarget: self) { model in
            model.stepHistory(direction == .undo ? .redo : .undo, manager)
        }
    }

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    /// The present as an undo state (what a restore must remember).
    var currentUndoState: ScribeUndoState {
        ScribeUndoState(dictation: dictation, parse: parse, approvedCodes: approvedCodes,
                        acceptedAugmentationIDs: acceptedAugmentationIDs,
                        augmentationOverrides: augmentationOverrides)
    }

    /// A version restore: the scribe opens the restored content with the
    /// PRE-restore state seeded as the first undo point — ⌘Z walks back
    /// to exactly what was replaced.
    func applyRestoredCase(id: String, dictation text: String, previous: ScribeUndoState) {
        boundCaseID = id
        step = .dictate
        dictation = text
        parse = nil
        pipelineOutput = nil
        restoredParseSeed = nil
        editsSinceParse = []
        approvedCodes = []
        clearDeIdSuggestions()
        clearAugmentation()
        vteFactors = []
        nicotineStatus = .none
        clearLateralityConfirmation()
        history.reset()
        _ = history.push(previous)
        _ = history.push(ScribeUndoState(dictation: text, parse: nil, approvedCodes: []))
        if let manager = undoManager {
            manager.registerUndo(withTarget: self) { model in
                model.stepHistory(.undo, manager)
            }
        }
    }

    /// Start a fresh note (⌘N): back to the dictate step with everything
    /// from the previous case cleared. State clearing only — no validation
    /// lives here, so there is nothing to get wrong. The destructive entry
    /// point is `requestNewNote`, which confirms first when there is
    /// unsaved work to lose.
    func startNewNote() {
        step = .dictate
        dictation = ""
        parse = nil
        pipelineOutput = nil
        restoredParseSeed = nil
        editsSinceParse = []
        approvedCodes = []
        clearDeIdSuggestions()
        clearAugmentation()
        clearLateralityConfirmation()
        boundCaseID = nil
        history.reset()
    }

    /// Open a stored case into the scribe: its dictation becomes the
    /// working text and edits track the bound case. Called by
    /// CasesController only for draft cases — signed and archived cases
    /// never open into an editable scribe.
    func openCase(id: String, dictation text: String) {
        boundCaseID = id
        step = .dictate
        dictation = text
        parse = nil
        pipelineOutput = nil
        restoredParseSeed = nil
        editsSinceParse = []
        approvedCodes = []
        clearDeIdSuggestions()
        clearAugmentation()
        clearLateralityConfirmation()
        history.reset()
    }

    /// A pending open that is waiting on the unsaved-work confirmation —
    /// the deferred transition, run only if the surgeon discards.
    struct PendingScribeOpen {
        let run: () -> Void
    }

    /// Presented when opening/creating/restoring a case would destroy
    /// unsaved scribe work — the same protection ⌘N has. Unbound scribe
    /// text was never persisted anywhere; it does not vanish silently.
    @Published private(set) var pendingOpen: PendingScribeOpen?

    /// The guarded entry point every case-opening path routes through.
    /// If the scribe holds unsaved work that is not already durable in
    /// the target case (a bound case autosaves per change, so rebinding
    /// to the SAME case loses nothing), the confirmation dialog rises;
    /// otherwise the open runs now.
    func requestOpen(_ open: @escaping () -> Void, targetCaseID: String?) {
        if hasUnsavedWork && boundCaseID != targetCaseID {
            pendingOpen = PendingScribeOpen(run: open)
        } else {
            open()
        }
    }

    /// The dialog's destructive branch.
    func confirmPendingOpen() {
        let open = pendingOpen
        pendingOpen = nil
        open?.run()
    }

    func cancelPendingOpen() {
        pendingOpen = nil
    }

    /// Drop the case binding without touching the case's stored content.
    func unbindCase() {
        boundCaseID = nil
    }

    // MARK: - New-note confirmation (⌘N)

    /// True when starting a fresh note would discard unsaved clinical
    /// work. ScribeEngine owns the single definition; the confirmation
    /// dialog keys off this so the app can never destroy a dictation on
    /// one keystroke without asking.
    var hasUnsavedWork: Bool {
        ScribeEngine.newNoteWouldDiscardWork(dictation: dictation, parse: parse, approvedCodes: approvedCodes)
    }

    /// Presented when ⌘N arrives while work would be lost.
    @Published private(set) var newNoteConfirmationNeeded = false

    /// ⌘N's entry point: confirm before wiping when the scribe holds work.
    func requestNewNote() {
        if hasUnsavedWork {
            newNoteConfirmationNeeded = true
        } else {
            startNewNote()
        }
    }

    func confirmNewNote() {
        newNoteConfirmationNeeded = false
        startNewNote()
    }

    func cancelNewNote() {
        newNoteConfirmationNeeded = false
    }

    // MARK: - Step transitions

    var canGoBack: Bool { step != .dictate }

    var canAdvance: Bool {
        switch step {
        case .dictate: return hasDictation
        case .review: return outputBlocker == nil
        case .output: return false
        }
    }

    var forwardTitle: String {
        switch step {
        case .dictate: return "Parse → Review"
        case .review: return "Generate Note"
        case .output: return "Done"
        }
    }

    /// Advance one step. Forward motion respects refusals: review → output
    /// is refused while the note refuses, and the blocking refusal surfaces
    /// through `outputBlocker` so the UI can show WHY, not just disable.
    func advance() {
        switch step {
        case .dictate:
            guard hasDictation else { return }
            beginReview()
        case .review:
            guard outputBlocker == nil else { return }
            step = .output
        case .output:
            break
        }
    }

    func goBack() {
        switch step {
        case .dictate:
            break
        case .review:
            step = .dictate
        case .output:
            step = .review
        }
    }

    private func beginReview() {
        // A fresh parse discards any restored seed — the dictation is
        // the source of truth again, never a stale undo state.
        restoredParseSeed = nil
        editsSinceParse = []
        // A fresh parse also means fresh augmentation state: the
        // suggestions and acceptances belong to the derivation they
        // were given on.
        clearAugmentation()
        clearLateralityConfirmation()
        rerunPipeline()
        parse = pipelineOutput?.parse
        // Fresh parse, fresh clinical-entity candidates: the OpenMed 3
        // battery reads the dictation (never the edited note) so its
        // claims stay anchored to what the surgeon said.
        clinicalEntities = ClinicalEntityBattery.extract(from: dictation)
        // A fresh parse means fresh coding suggestions; approvals belong to
        // the parse they were given on, so a re-parse starts clean.
        approvedCodes = []
        clearDeIdSuggestions()
        step = .review
    }

    /// Re-run the whole derivation through the pipeline entry point.
    /// Pure and deterministic — same inputs, same bytes, so calling it
    /// after every review change is exactly how the replay log stays
    /// the truth of what the note derived from. Accepted augmentation
    /// rides as caller-supplied override records: the pipeline verifies
    /// each old value and refuses a stale one (the caller then drops
    /// it — `reconcileAugmentation`), so the log's overrides are
    /// always the verified acceptance trail.
    private func rerunPipeline() {
        pipelineOutput = AgentPipeline.run(
            input: PipelineInput(
                dictation: dictation,
                edits: editsSinceParse,
                restoredParse: restoredParseSeed,
                commsLanguage: commsLanguage,
                customProcedures: procedureCatalog.customProcedures.isEmpty
                    ? nil : procedureCatalog.customProcedures),
            overrides: augmentationOverrides)
    }

    /// A review state restored wholesale (undo/redo, version restore)
    /// that seeds the parse stage instead of a fresh fold. The log
    /// records the seed verbatim, so replay reproduces it.
    private var restoredParseSeed: ScribeParse? {
        didSet { editsSinceParse = [] }
    }

    // MARK: - Augmentation (mission 2.3 — quarantined AI suggestions)
    /// The accepted suggestions, keyed by override identity. Acceptance
    /// is the ONLY event that lets model text enter a note — through a
    /// PipelineOverride the pipeline itself verifies — and a fresh
    /// parse or case open starts clean: acceptances belong to the
    /// derivation state they were given on. The decisions live in the
    /// check-gated `AugmentationSession`; this model holds and
    /// forwards (the doctrine every other derivation decision
    /// already follows).
    private var augmentationSession = AugmentationSession()
    /// The accepted suggestions' identity keys, mirrored from the
    /// session for the surfaces that watch acceptance bookkeeping (the
    /// undo timeline, the case draft's autosave). Identity is
    /// field + quoted-old + proposed-new (wave-2 review, F2): the
    /// `pass:field` id is display bookkeeping, never acceptance.
    @Published private(set) var acceptedAugmentationIDs: Set<String> = []

    /// The override records riding the derivation (built on
    /// acceptance; verified by the pipeline on every re-run). A stale
    /// record is refused by the pipeline and dropped here — never
    /// silently re-applied against a note it no longer quotes.
    @Published private(set) var augmentationOverrides: [PipelineOverride] = []

    /// The report's suggestions (all four passes, canonical order).
    var augmentationSuggestions: [FieldSuggestion] {
        augmentation.report?.suggestions ?? []
    }
    /// The accepted subset that is still live in the current report
    /// (identity-keyed, wave-2 review F2 — the same id with different
    /// values after a re-review is NOT accepted).
    var acceptedAugmentationSuggestions: [FieldSuggestion] {
        augmentationSession.acceptedSuggestions
    }

    /// Honest sentences for acceptances a re-review orphaned or an
    /// edit invalidated — rendered on the review surface like the
    /// passes' own notices (data, not chrome). A drop is never
    /// silent.
    @Published private(set) var augmentationDropNotices: [String] = []

    /// The Mac's user, recorded as the accepting surgeon on the
    /// override trail. The scribe surface has no signed-in identity;
    /// the case-signing dialog remains the authoritative name record,
    /// and mission 4.1's roster owns per-surgeon identity properly.
    private var acceptingSurgeon: String {
        NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The review surface's single entry point: run the four passes
    /// against the CURRENT derivation state (dictation + the note the
    /// deterministic core just built, including accepted values).
    func requestAugmentation() {
        guard case .built(let note)? = pipelineOutput?.note else { return }
        augmentation.review(dictation: dictation, note: note)
    }

    /// Accept or reject one suggestion, field-by-field. Acceptance
    /// builds the PipelineOverride (old value = the suggestion's
    /// verbatim quote of the note; new = the proposal; who; when) and
    /// re-runs the derivation WITH it — the pipeline verifies the old
    /// value and applies the new one. Rejection (or un-acceptance)
    /// removes the record; the value returns to what the core built.
    func toggleAugmentationSuggestion(_ suggestion: FieldSuggestion) {
        if augmentationSession.isAccepted(suggestion) {
            augmentationSession.reject(suggestion)
        } else {
            augmentationSession.accept(suggestion, surgeon: acceptingSurgeon, at: Date())
        }
        syncAugmentationState()
        rerunPipeline()
        reconcileAugmentation()
    }

    func isAccepted(_ suggestion: FieldSuggestion) -> Bool {
        augmentationSession.isAccepted(suggestion)
    }

    /// True when the suggestion's override was verified and carried by
    /// the pipeline's log (i.e. its value is IN the note now, with its
    /// acceptance trail intact).
    func isApplied(_ suggestion: FieldSuggestion) -> Bool {
        guard let log = pipelineOutput?.log else { return false }
        return log.overrides.contains { Self.isOverride($0, for: suggestion) }
    }

    private static func isOverride(_ override: PipelineOverride, for suggestion: FieldSuggestion) -> Bool {
        guard case .noteField(let field, let newValue) = override.newValue else { return false }
        return field == suggestion.field && newValue == suggestion.proposedValue
    }

    /// Drop acceptances the pipeline refused (a parse edit changed the
    /// note, so the override's old value no longer quotes it). The
    /// suggestion returns to pending — the surgeon re-reviews it
    /// against the new state; nothing re-applies silently. Wave-2
    /// review (F3): the drop is never silent — it surfaces a notice
    /// and an undo point, so ⌘Z restores the acceptance.
    private func reconcileAugmentation() {
        guard let applied = pipelineOutput?.log.overrides else { return }
        let dropped = augmentationSession.reconcile(appliedOverrides: applied)
        syncAugmentationState()
        guard !dropped.isEmpty else { return }
        augmentationDropNotices = dropped.map { suggestion in
            "The accepted '\(suggestion.field.rawValue)' suggestion no longer matches the note the deterministic core built — the acceptance returned to pending. Nothing was re-applied silently; ⌘Z restores it."
        }
        rerunPipeline()
        pushUndoState()
    }

    /// The note as the surgeon signs it: the derivation's note with
    /// `.modelAssisted` stamped on exactly the accepted-and-applied
    /// fields (the second legitimate writer of that origin).
    var stampedNote: ProvenancedNote? {
        guard case .built(let note)? = pipelineOutput?.note else { return nil }
        return AugmentationAcceptance.stampedNote(
            note, accepted: acceptedAugmentationSuggestions,
            appliedOverrides: pipelineOutput?.log.overrides ?? [])
    }

    /// The G5 agent-output gate's verdict on the current state — the
    /// check-gated session's computation, forwarded (evidence only:
    /// note + suggestions + acceptance + trail, never a network
    /// call). `.pass` is the product's promise: no unaccepted AI text
    /// in the note, provenance complete on every model-touched field.
    var agentOutputGateVerdict: AgentOutputGate.Verdict? {
        guard case .built(let note)? = pipelineOutput?.note else { return nil }
        return augmentationSession.gateVerdict(
            note: note, appliedOverrides: pipelineOutput?.log.overrides ?? [])
    }

    /// The gate verdict as the artifact boundaries consume it (wave-2
    /// review, F1): nil when nothing blocks (no augmentation state —
    /// the deterministic floor never blocks — or a pass); the refusal
    /// sentences rendered otherwise.
    var agentOutputGateBlocker: String? {
        AgentOutputGate.releaseRefusal(for: agentOutputGateVerdict)
    }

    /// A report landed from the controller: route it through the
    /// session (a re-review REPLACES the report the acceptances were
    /// made against — orphans surface, never re-key); nil is a reset.
    private func augmentationReportLanded(_ report: AugmentationReport?) {
        guard let report else {
            // A reset (fresh parse, new note, case open): the
            // acceptance state clears with the report it belonged to.
            augmentationSession.reset()
            acceptedAugmentationIDs = []
            augmentationOverrides = []
            augmentationDropNotices = []
            return
        }
        augmentationDropNotices = []
        let orphaned = augmentationSession.replaceReport(report)
        if !orphaned.isEmpty {
            // Wave-2 review (F2): the acceptance's value STAYS in the
            // note (nothing changes silently under the surgeon); the
            // gate now fails the orphan trail, and every release
            // boundary refuses until the surgeon re-accepts or
            // rejects the new proposal.
            augmentationDropNotices = orphaned.map { suggestion in
                "A newer review replaced the report behind the accepted '\(suggestion.field.rawValue)' suggestion — its value stays in the note, and every release (copy, export, patient sheet, sign) refuses until you re-accept or reject the new proposal."
            }
        }
        syncAugmentationState()
    }

    /// Mirror the session's state into the published bookkeeping the
    /// surfaces and the undo timeline watch.
    private func syncAugmentationState() {
        acceptedAugmentationIDs = augmentationSession.acceptedIdentities
        augmentationOverrides = augmentationSession.ridingOverrides
    }

    /// The riding override records as a publisher (the case draft's
    /// autosave watches it so an acceptance is durable the moment the
    /// review screen shows it — the kill -9 doctrine).
    var augmentationOverridesPublished: Published<[PipelineOverride]>.Publisher {
        $augmentationOverrides
    }

    /// Drop the report, every acceptance, and the override trail (a
    /// fresh parse, a new note, a case open).
    private func clearAugmentation() {
        augmentationSession.reset()
        acceptedAugmentationIDs = []
        augmentationOverrides = []
        augmentationDropNotices = []
        augmentation.reset()
    }

    // MARK: - Review step

    func apply(_ edit: ScribeEdit) {
        guard parse != nil else { return }
        // Every attempt rides the derivation — the pipeline folds the
        // same edits the engine would, refusals included, so the log
        // records exactly what the review screen did.
        editsSinceParse.append(edit)
        rerunPipeline()
        parse = pipelineOutput?.parse
        // An edit that changes coding (a different side or procedure) drops
        // approvals that no longer apply — an approved code must always be
        // one the edited parse still suggests.
        let live = pipelineOutput?.coding.suggestions ?? []
        approvedCodes = approvedCodes.filter { live.contains($0) }
        // An edit may also invalidate accepted augmentation (the note's
        // values changed, so an override's old value no longer quotes
        // them): the pipeline refused it, and the acceptance drops —
        // the suggestion returns to pending, never silently re-applied.
        reconcileAugmentation()
        pushUndoState()
    }

    func toggleApproval(_ suggestion: CPTSuggestion) {
        if approvedCodes.contains(suggestion) {
            approvedCodes.removeAll { $0 == suggestion }
        } else {
            approvedCodes.append(suggestion)
        }
        pushUndoState()
    }

    func isApproved(_ suggestion: CPTSuggestion) -> Bool {
        approvedCodes.contains(suggestion)
    }

    // MARK: - De-ID suggestions (mission 2.6 — the NER link layer)

    /// The model-flagged spans the surgeon accepted, by suggestion id.
    /// Acceptance is the ONLY event that lets a model span reach a
    /// document (`acceptedAugmentingProvider`), and a fresh parse or
    /// case open starts clean — acceptances belong to the candidates
    /// they were given on.
    @Published private(set) var acceptedSuggestionIDs: Set<String> = []

    /// Suggestion cache, keyed by the dictation text: the NER pass is
    /// real work (tens of ms) and the dictation is fixed while a parse
    /// is live, so the candidates compute once per parse, lazily.
    private var deIdSuggestionCache: (dictation: String, suggestions: [DeIdSuggestion])?

    /// The combined rules-vs-model candidate list for the current
    /// dictation (document order). With no provider — artifact absent,
    /// unverified, or unloaded — this is the rules-only list: the
    /// deterministic floor, honestly labeled.
    var deIdSuggestions: [DeIdSuggestion] {
        guard let dictationText = parse?.dictation,
              !dictationText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return [] }
        if let cache = deIdSuggestionCache, cache.dictation == dictationText {
            return cache.suggestions
        }
        let suggestions = NERLink.suggestions(for: dictationText,
                                              augmenting: nerModel.provider)
        deIdSuggestionCache = (dictationText, suggestions)
        return suggestions
    }

    /// The suggestions with provenance resolved: accepted model
    /// candidates carry `.modelAssisted`, everything else stays
    /// `.deterministic` (the one legitimate writer is acceptance).
    var resolvedDeIdSuggestions: [DeIdSuggestion] {
        NERLink.resolve(deIdSuggestions, accepted: acceptedSuggestionIDs)
    }

    func isAccepted(_ suggestion: DeIdSuggestion) -> Bool {
        acceptedSuggestionIDs.contains(suggestion.id)
    }

    /// Accept or reject one model-flagged candidate. Nothing else
    /// changes here — the teaching copy, grade, release gate, and
    /// export all re-derive from the acceptance set on next read, and
    /// nothing applies without this explicit decision.
    func toggleDeIdSuggestion(_ suggestion: DeIdSuggestion) {
        if acceptedSuggestionIDs.contains(suggestion.id) {
            acceptedSuggestionIDs.remove(suggestion.id)
        } else {
            acceptedSuggestionIDs.insert(suggestion.id)
        }
    }

    /// The acceptance gate for every augmented surface: the provider
    /// filtered to exactly the accepted spans — or nil when nothing is
    /// accepted, which is byte-for-byte today's rules-only output.
    private var acceptedAugmentingProvider: (any NERProvider)? {
        guard let provider = nerModel.provider, !acceptedSuggestionIDs.isEmpty else {
            return nil
        }
        return NERLink.acceptedSpans(from: provider, accepted: acceptedSuggestionIDs)
    }

    /// Drop the cached candidates and every acceptance (a fresh parse,
    /// a new note, a case open — candidates belong to their dictation).
    private func clearDeIdSuggestions() {
        deIdSuggestionCache = nil
        acceptedSuggestionIDs = []
    }

    // MARK: - Derived output
    /// The comms stage of the current derivation — the comms surface
    /// reads this instead of calling PatientComms directly, so every
    /// stage of every note runs through the one pipeline entry point.
    /// A sheet request for a procedure that is not the derivation's
    /// own runs the SAME typed comms step for it (never a guess).
    func pipelineComms(procedureID: String) -> CommsOutcome {
        guard let output = pipelineOutput else {
            return .refused(AgentPipeline.commsRefusalWithoutProcedure(catalog: procedureCatalog))
        }
        if output.parse.procedure?.id == procedureID {
            return output.comms
        }
        return AgentPipeline.commsGenerateStep.run(
            CommsRequest(procedureID: procedureID, language: commsLanguage))
    }


    var coding: (suggestions: [CPTSuggestion], refusals: [String]) {
        guard let output = pipelineOutput else { return ([], []) }
        return (output.coding.suggestions, output.coding.refusals)
    }

    /// The ONE rendering of the reviewed note (wave-2 review, F4):
    /// the pipeline's note — accepted overrides applied — plus the
    /// provenance footer when model-assisted values ride it. Copy
    /// Note, the exports, and the sign seam all derive from this
    /// text; with zero acceptances it is byte-identical to the
    /// pipeline's own plain text (the deterministic floor).
    var notePlainText: String? {
        guard case .built(let note)? = pipelineOutput?.note else { return nil }
        return AugmentationAcceptance.reviewedNoteText(
            note: note.note,
            appliedOverrides: pipelineOutput?.log.overrides ?? [])
    }

    /// The refusal that blocks Output, or nil when the note builds. This is
    /// the navigation gate; the UI shows the string next to the disabled
    /// forward control so a blocked flow is explained, never mysterious.
    var outputBlocker: String? {
        guard let output = pipelineOutput else {
            return "Dictate first — there is nothing to review yet."
        }
        switch output.note {
        case .built: return nil
        case .refused(let refusal): return refusal
        }
    }

    var teachingCopy: (scrubbed: String, report: String) {
        guard let parse else { return ("", "") }
        return ScribeEngine.teachingCopy(from: parse, augmenting: acceptedAugmentingProvider,
                                         knownNames: practiceRosterNames())
    }

    var teachingRiskGrade: DeIdRiskGrade? {
        parse.map { ScribeEngine.teachingRiskGrade(from: $0, augmenting: acceptedAugmentingProvider,
                                                   knownNames: practiceRosterNames()) }
    }

    /// The de-ID release gate for THIS parse, roster-aware so the gate,
    /// the badge, and the copy it grades can never disagree (mission
    /// 4.1 — the export and copy surfaces read this, not the engine
    /// directly).
    var teachingReleaseGate: TeachingReleaseGate? {
        parse.map { ScribeEngine.teachingReleaseGate(from: $0, augmenting: acceptedAugmentingProvider,
                                                     knownNames: practiceRosterNames()) }
    }

    /// The PHI Guardian walk for THIS parse (mission 5.1): the same
    /// dictation, the same surrogate-mode scrub, the same
    /// accepted-augmentation gate, and the same roster the teaching copy
    /// scrubs under — the walk can never disagree with the copy it
    /// protects.
    var phiguardWalk: PHIGuardianWalk? {
        guard let parse else { return nil }
        // The roster rides the same feed the teaching copy scrubs with.
        // A bound local — not a seventh inline `practiceRosterNames()`
        // seam pass — keeps the roster-feed inventory the practice
        // checks pin at its six known teaching sites; the walk is a
        // READER of the seam, and PHIGuardianChecks pins this feed.
        let roster = practiceRosterNames()
        return PHIGuardian.walk(document: parse.dictation, knownNames: roster,
                                augmenting: acceptedAugmentingProvider)
    }


    /// The complete export artifact — note, approved codes, teaching copy,
    /// De-ID report footer — exactly as the .txt export writes it. The
    /// note section is the ONE rendering (wave-2 review, F4); the
    /// surgeon's accepted de-ID suggestions ride the same acceptance
    /// gate (and the roster rides the teaching copy — mission 4.1).
    var exportDocument: String {
        guard let parse else { return "" }
        return ScribeEngine.exportDocument(from: parse, approvedCodes: approvedCodes,
                                           augmenting: acceptedAugmentingProvider,
                                           renderedNote: notePlainText,
                                           knownNames: practiceRosterNames())
    }


    // MARK: - Audit persistence

    /// Where the export audit trail lives on disk. All store logic is
    /// SurgeonKit's check-gated `AuditLogStore`; this model only seeds,
    /// forwards, and reports.
    private let auditStore = AuditLogStore(directory: AuditLogStore.defaultDirectory())

    /// The store's refusal, verbatim, when a load or append fails. Non-nil
    /// means the audit trail needs attention — the export itself is never
    /// blocked by it, and the trail is never silently reset.
    @Published private(set) var auditNotice: String?

    /// True when the trail's damage is exactly the recoverable
    /// interrupted-append crash window — the notice then offers the
    /// verified, history-preserving repair.
    @Published private(set) var auditRepairAvailable = false

    /// An export artifact plus its prepared (NOT yet committed) audit
    /// entry. The `exportPerformed` record is committed only after the
    /// file write succeeded, so a failed write is never recorded as a
    /// performed export — the append-only trail stays truthful.
    struct PreparedExport {
        let document: String
        let entry: AuditEntry?
    }

    /// Build the export document and its audit entry WITHOUT touching the
    /// store. A store that refuses to prove its chain is reported through
    /// `auditNotice` and receives no writes — the note still exports; the
    /// trail is never reset, never extended while unproven.
    func prepareExport() -> PreparedExport {
        guard let parse else { return PreparedExport(document: "", entry: nil) }
        var head = AuditLog.genesisPreviousHash
        var storeIsProvable = false
        switch auditStore.load() {
        case .success(let loaded):
            head = loaded.log.entries.last?.entryHash ?? AuditLog.genesisPreviousHash
            storeIsProvable = true
        case .failure(let refusal):
            reportAuditRefusal(refusal)
        }
        let document = ScribeEngine.exportDocument(from: parse, approvedCodes: approvedCodes,
                                                   augmenting: acceptedAugmentingProvider,
                                                   renderedNote: notePlainText,
                                                   knownNames: practiceRosterNames())
        guard storeIsProvable else { return PreparedExport(document: document, entry: nil) }
        let entry = ScribeEngine.exportAuditEntry(
            for: parse, approvedCodes: approvedCodes, augmenting: acceptedAugmentingProvider,
            knownNames: practiceRosterNames(),
            previousHash: head, timestamp: Date())
        return PreparedExport(document: document, entry: entry)
    }

    /// Commit the prepared entry — ONLY after the exported file was
    /// written. A store that refuses (or whose head moved since prepare)
    /// is reported; the export itself has already succeeded, so the
    /// failure is a notice, never a lost file.
    func commitExport(_ prepared: PreparedExport) {
        guard let entry = prepared.entry else { return }
        do {
            try auditStore.append(contentsOf: [entry])
        } catch {
            reportAuditRefusal((error as? AuditLogStoreError)
                ?? .entryDoesNotChain(index: 0, problem: "\(error)"))
        }
    }

    // MARK: - Claim-bundle export (mission 3.2 — the workbench's own
    // audited exit, the same write-then-commit contract as the note)

    /// A claim bundle plus its prepared (NOT yet committed) audit
    /// entry, or the refusal that stopped the export before any write
    /// — SafetyInterlocks' own sentence when the coding step carries a
    /// live confirmation refusal (unconfirmed/contradicted bilateral).
    struct PreparedClaimBundle {
        let document: String
        let entry: AuditEntry?
        let refusal: String?
    }

    /// Build the claim bundle and its audit entry WITHOUT touching the
    /// store. The interlock derivation gates first: a bilateral case
    /// whose side is unconfirmed (or contradicted) refuses here, so an
    /// unconfirmed-bilateral claim never leaves the app. A store that
    /// refuses to prove its chain is reported through `auditNotice` and
    /// receives no writes — the same never-reset doctrine as the note.
    func prepareClaimBundleExport() -> PreparedClaimBundle {
        if let blocker = ClaimBundleComposer.exportBlocker(interlockPreview: interlockPreview) {
            return PreparedClaimBundle(document: "", entry: nil, refusal: blocker)
        }
        guard let parse else { return PreparedClaimBundle(document: "", entry: nil, refusal: nil) }
        var head = AuditLog.genesisPreviousHash
        var storeIsProvable = false
        switch auditStore.load() {
        case .success(let loaded):
            head = loaded.log.entries.last?.entryHash ?? AuditLog.genesisPreviousHash
            storeIsProvable = true
        case .failure(let refusal):
            reportAuditRefusal(refusal)
        }
        let document = ClaimBundleComposer.compose(
            approvedCodes: approvedCodes, procedureID: parse.procedure?.id, at: Date())
        guard storeIsProvable else {
            return PreparedClaimBundle(document: document, entry: nil, refusal: nil)
        }
        let entry = ClaimBundleComposer.auditEntry(
            approvedCodes: approvedCodes, procedureID: parse.procedure?.id,
            previousHash: head, timestamp: Date())
        return PreparedClaimBundle(document: document, entry: entry, refusal: nil)
    }

    /// Commit the prepared claim-bundle entry — ONLY after the bundle
    /// file was written. The write already succeeded, so a refusing
    /// store is a notice, never a lost file.
    func commitClaimBundleExport(_ prepared: PreparedClaimBundle) {
        guard let entry = prepared.entry else { return }
        do {
            try auditStore.append(contentsOf: [entry])
        } catch {
            reportAuditRefusal((error as? AuditLogStoreError)
                ?? .entryDoesNotChain(index: 0, problem: "\(error)"))
        }
    }

    /// Audit the patient-sheet .txt export (the comms surface's own file
    /// action) — PHI-free detail: stable procedure id and language only.
    func recordPatientSheetExport(procedureID: String, language: CommsLanguage) {
        recordAudit(kind: .patientSheetExported,
                    detail: "procedure=\(procedureID);language=\(language.rawValue);sections=sheet+explainer")
    }

    /// Audit Copy Note — the full operative note moved to the pasteboard.
    func recordNoteCopied() {
        recordAudit(kind: .noteCopied, detail: "artifact=note")
    }

    /// Audit Copy Teaching Copy — the scrubbed teaching copy moved to the
    /// pasteboard, with its grade and whether the release gate's
    /// acknowledgment was given.
    func recordTeachingCopyCopied(grade: DeIdRiskGrade, reviewCandidates: Int, acknowledged: Bool) {
        recordAudit(kind: .teachingCopyExported,
                    detail: "artifact=teachingCopy;grade=\(grade.rawValue);reviewCandidates=\(reviewCandidates);acknowledged=\(acknowledged)")
    }

    /// Audit the patient-sheet Copy action — a document leaving the app
    /// through the pasteboard.
    func recordPatientSheetCopied(language: CommsLanguage) {
        recordAudit(kind: .noteCopied, detail: "artifact=patientSheet;language=\(language.rawValue)")
    }

    // MARK: - Pre-op packet + post-op guardian (PS-5)

    /// The assembled packet for the current procedure (draft until
    /// signed). Assembled from the practice library ONLY — no model
    /// call exists in the path.
    @Published private(set) var preOpPacket: PreOpPacket?
    /// The last packet refusal sentence (assembly, signing, or the
    /// named unsigned-export refusal), surfaced verbatim.
    @Published var packetNotice: String?
    /// The surgeon-confirmed touchpoints per case id — the only
    /// completed state there is (session-scoped here; every
    /// confirmation also lands in the durable audit trail).
    @Published private(set) var followUpAttestations: [String: [TouchpointKind: Date]] = [:]

    /// Assemble the packet for a procedure: requires the practice
    /// profile and a rostered surgeon (the packet carries the
    /// practice's name and a signer — Kestrel refuses to invent
    /// either). One content-free audit entry lands on success.
    func assemblePacket(procedure: SurgicalProcedure,
                        profile: PracticeProfile?,
                        roster: [SurgeonEntry],
                        language: CommsLanguage) {
        packetNotice = nil
        guard let profile else {
            preOpPacket = nil
            packetNotice = "No practice profile is saved — the packet carries the practice's name and contact, and Kestrel refuses to invent them. Save the profile in Settings ▸ Practice, then assemble again."
            return
        }
        guard let surgeon = roster.first(where: { $0.role == .surgeon }) else {
            preOpPacket = nil
            packetNotice = "No rostered surgeon exists to carry the packet — add surgeons in Settings ▸ Practice first. Nothing was assembled."
            return
        }
        switch PreOpPacket.assemble(procedure: procedure, profile: profile,
                                    rosterSurgeon: surgeon, patientLanguage: language,
                                    assembledAt: Date()) {
        case .failure(let refusal):
            preOpPacket = nil
            packetNotice = refusal
        case .success(let packet):
            preOpPacket = packet
            recordAudit(kind: .packetAssembled,
                        detail: "procedure=\(procedure.id);documents=3;language=\(language.rawValue)")
        }
    }

    /// Sign the packet as a rostered surgeon; the refusal (wrong
    /// role) surfaces verbatim. One content-free audit entry on
    /// success — the roster entry's id, never a name.
    func signPacket(as surgeon: SurgeonEntry) {
        guard let packet = preOpPacket else { return }
        switch packet.signing(as: surgeon, at: Date()) {
        case .failure(let refusal):
            packetNotice = refusal
        case .success(let signed):
            preOpPacket = signed
            packetNotice = nil
            recordAudit(kind: .packetSigned,
                        detail: "procedure=\(packet.procedure.id);surgeonID=\(surgeon.id)")
        }
    }

    /// Prepare the signed packet's export: the document bytes plus
    /// the prepared (NOT yet committed) audit entry. An unsigned
    /// packet refuses by name — the sentence the sheet shows.
    func preparePacketExport() -> Result<(text: String, entry: AuditEntry), PreOpPacketExportRefusal> {
        guard let packet = preOpPacket else {
            return .failure(.unsignedPacket(procedureName: ""))
        }
        switch packet.exportPlainText() {
        case .failure(let refusal):
            return .failure(refusal)
        case .success(let text):
            guard case .success(let loaded) = auditStore.load() else {
                return .failure(.unsignedPacket(procedureName: packet.procedure.name))
            }
            let head = loaded.log.entries.last?.entryHash ?? AuditLog.genesisPreviousHash
            return .success((text, packet.auditEntryExported(previousHash: head, timestamp: Date())))
        }
    }

    /// Commit the prepared export entry — ONLY after the file was
    /// written (write-then-commit, the export doctrine).
    func commitPacketExport(_ entry: AuditEntry) {
        do {
            try auditStore.append(contentsOf: [entry])
        } catch {
            reportAuditRefusal((error as? AuditLogStoreError)
                ?? .entryDoesNotChain(index: 0, problem: "\(error)"))
        }
    }

    /// The surgeon confirms one completed touchpoint: recorded here
    /// (session-scoped display state) and in the durable trail —
    /// one content-free entry, labels only.
    func attestTouchpoint(caseID: String, procedureID: String, kind: TouchpointKind) {
        var byCase = followUpAttestations[caseID] ?? [:]
        byCase[kind] = Date()
        followUpAttestations[caseID] = byCase
        recordAudit(kind: .touchpointAttested,
                    detail: "procedure=\(procedureID);touchpoint=\(kind.rawValue)")
    }

    private func recordAudit(kind: AuditEventKind, detail: String) {
        do {
            try auditStore.append(kind: kind, timestamp: Date(), detail: detail)
        } catch {
            reportAuditRefusal((error as? AuditLogStoreError)
                ?? .entryDoesNotChain(index: 0, problem: "\(error)"))
        }
    }

    /// Surface a store refusal and detect whether the damage is the
    /// recoverable interrupted-append shape (the notice then offers the
    /// verified repair).
    private func reportAuditRefusal(_ refusal: AuditLogStoreError) {
        auditNotice = refusal.description
        if case .success(.interruptedAppend) = auditStore.recoveryPlan() {
            auditRepairAvailable = true
        } else {
            auditRepairAvailable = false
        }
    }

    /// The operator's explicit repair of an interrupted append: re-anchor
    /// forward over the crash window, preserving every stored entry.
    func repairAuditTrail() {
        switch auditStore.recoverInterruptedAppend() {
        case .success(let recovered):
            auditRepairAvailable = false
            if case .verified(let count, let head) = recovered.condition {
                auditNotice = "Audit trail repaired — \(count) entries now verified through head \(String(head.prefix(8)))…. Every entry was preserved; nothing was reset."
            } else {
                auditNotice = nil
            }
        case .failure(let refusal):
            // The damage is not (or no longer) the recoverable shape — the
            // refusal stands, reported with the exact finding.
            reportAuditRefusal(refusal)
        }
    }

    /// Dismiss an audit notice once read.
    func clearAuditNotice() {
        auditNotice = nil
    }
}
