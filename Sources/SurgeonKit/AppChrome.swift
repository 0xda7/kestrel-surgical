// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 1.4 — the full EN/ES product chrome. Until now the app's own
// surface (scribe flow, cases, knowledge, settings, menus, dialogs) was
// English-only while onboarding, help, patient comms, and the shortcuts
// sheet followed the stored language — the "language choice ignored"
// finding. Every user-facing string in the app layer now lives in this
// one keyed table; the parity check holds both languages to the same
// vocabulary, and a source-scan check refuses any new bare string
// literal in a user-facing SwiftUI position — a string that lives
// outside this table is a string that drifts.
//
// Boundary, stated honestly: engine refusal messages (the deterministic
// core's clinical vocabulary) remain English — they are check-pinned
// logic output, not chrome, and translating them is a core-mission
// decision, not a chrome sweep. Everything the surgeon reads as UI
// follows the language choice, live, immediately.

/// Every user-facing string in the app chrome, EN/ES. CaseIterable so
/// the parity check can prove per key that both languages carry a
/// non-empty string.
public enum AppChromeKey: String, CaseIterable, Sendable {
    // Sidebar & workspace (beyond WorkspaceChrome's sections/shortcuts)
    case sidebarWorkspaceLabel
    // Scribe flow
    case stepDictate
    case stepReview
    case stepOutput
    case indicatorCurrent
    case indicatorDone
    case indicatorNotStarted
    case navBack
    case navKnowledge
    case forwardParse
    case forwardGenerate
    case forwardDone
    case blockedPrefix
    // Dictate
    case dictateTitle
    case dictateStart
    case dictateStop
    case dictateMatchEmpty
    case dictateMatchFound
    case dictateMatchNone
    case dictateNoTranscriptYet
    case dictateOpenDictationSettings
    case clinicalEntitiesHeading
    case clinicalEntitiesNone
    case wizardTitle
    case wizardSubtitle
    case wizardLanguagePrompt
    case wizardIdentityPrompt
    case wizardIdentityPlaceholder
    case wizardIdentityNote
    case wizardDictationPrompt
    case wizardDictationProbe
    case wizardDictationNote
    case wizardDictationNotReady
    case wizardEnginePrompt
    case wizardEngineProbe
    case wizardEngineReachable
    case wizardEngineNote
    case wizardBack
    case wizardSkip
    case wizardNext
    case wizardDone
    case helpManualButton
    case helpKnownIssuesButton
    case healthHeading
    case healthReprobe
    case healthEmpty
    case laDoseTitle
    case laDoseDone
    case laDoseInputs
    case laDoseAgent
    case laDoseWeight
    case laDoseConcentration
    case laDoseVolume
    case laDoseVerdict
    case laDoseRecord
    case laDoseRecorded
    case safetyTitle
    case safetyVTETogglePrefix
    case safetyNicotineStatus
    case safetyDoseTool
    case safetyNicotineNone
    case safetyNicotineCurrent
    case safetyNicotineCessation
    case dictateListening
    case dictatePause
    case dictateResume
    case dictatePausedStatus
    case dictateVoiceCommandHint
    case dictateEditorHint
    case dictateParseButton
    case loadDemoMenu
    case classicSample
    // Review
    case reviewNothingParsed
    case fieldPreop
    case fieldPostop
    case fieldEBL
    case fieldTourniquet
    case fieldComplications
    case fieldDressing
    case fieldDisposition
    case fieldProcedure
    case fieldChoose
    case fieldLaterality
    case sideLeft
    case sideRight
    case sideBilateral
    case lateralityRequiredNote
    case lateralityOptionalNote
    case lateralityNoneNote
    case lateralityNoProcedureNote
    case procedurePickerHint
    case reviewCPTHeading
    case reviewNoSuggestions
    case reviewApprove
    case reviewApproveHelp
    case reviewNotePreview
    // Output
    case outputNoteHeading
    case outputNoteRefused
    case outputCodesHeading
    case outputNoCodes
    case outputTeachingHeading
    case outputRiskGreen
    case outputRiskYellow
    case outputRiskOrange
    case outputRiskRed
    case outputCopyNote
    case outputCopyTeaching
    case outputPatientSheet
    case outputExportText
    case outputExportPDF
    // Cases
    case casesTitle
    case casesSubtitle
    case casesBound
    case casesNewCase
    case casesSearchPlaceholder
    case casesEmpty
    case casesNoMatch
    case casesCreateFirst
    case statusDraft
    case statusSigned
    case statusArchived
    case actionOpenInScribe
    case actionSign
    case actionView
    case actionArchive
    case actionHistory
    case recoveryHeading
    case recoveryDismiss
    case recoveryReplayedNote
    case recoveryTornNote
    case recoveryDamagedNote
    case recoveryManifestRebuiltNote
    case recoveryHealedNote
    case recoveryDroppedNote
    case recoveryQuarantinedPrefix
    case storeUnavailableTitle
    case storeUnavailableBody
    case newCaseTitle
    case newCaseTitlePlaceholder
    case newCaseStartFrom
    case newCaseTemplatePreview
    case newCaseCaption
    case newCaseCreate
    case cancel
    case signTitle
    case signBody
    case signSurgeonField
    case signCaption
    case signButton
    case historyTitle
    case historyCaption
    case historySelectHint
    case historyRestore
    case historyRestoreFrozenHelp
    case historyVersionsSuffix
    case historyCharacters
    case whyCreated
    case whyAutosave
    case whyManual
    case whyRestore
    case whySign
    case detailDictation
    case detailSignedNote
    case detailSignature
    case detailSignedBy
    case detailContentHash
    case close
    // Knowledge
    case knowledgeTitle
    case knowledgeSubtitle
    case knowledgeAskPlaceholder
    case knowledgeAsk
    case knowledgeCitations
    case knowledgeSelectHint
    case knowledgeAbstained
    case knowledgeAbstainCaption
    case knowledgeTryThese
    case knowledgeFooter
    // Comms sheet chrome
    case commsLanguage
    case commsCopy
    case commsExport
    case commsDone
    case commsExportFailed
    // Help window chrome
    case helpTitle
    case helpSubtitle
    case helpLanguage
    // Settings (provider pane)
    case settingsInference
    case settingsEndpointCaption
    case settingsLoopbackGood
    case settingsLoopbackBad
    case settingsEndpointField
    case settingsSave
    case settingsSaveHelp
    case settingsTesting
    case settingsTestButton
    case settingsSaved
    case settingsNoContact
    case settingsContacting
    case settingsReset
    case settingsResetHelp
    case settingsBodyOne
    case settingsBodyTwo
    case settingsReachableModels
    case settingsReachable
    // Settings (consent gate — mission 2.2)
    case settingsConsentTitle
    case settingsConsentCaption
    case settingsConsentGranted
    case settingsConsentAbsent
    case settingsConsentGrant
    case settingsConsentGrantHelp
    case settingsConsentWithdraw
    case settingsConsentWithdrawHelp
    // Model Manager (mission 2.4 — Settings ▸ Models)
    case settingsModelsTab
    case settingsInferenceTab
    case modelsIntro
    case modelsDownloadButton
    case modelsStateAbsent
    case modelsStateDownloading
    case modelsStateVerifying
    case modelsStateVerifiedReady
    case modelsStateCorruptRefusedPrefix
    case modelsPathNote
    case modelsBadgeHeading
    case modelsSpecFormat
    case modelsSpecFormatNoContext
    // Procedure Manager (mission 3.1 — Settings ▸ Procedures)
    case settingsProceduresTab
    case procMgrIntro
    case procMgrBuiltInNote
    case procMgrEmpty
    case procMgrAddButton
    case procMgrImportButton
    case procMgrExportButton
    case procMgrEditButton
    case procMgrDeprecateButton
    case procMgrDeprecatedBadge
    case procMgrHistoryHeading
    case procMgrVersionFormat
    case procMgrVersionDeprecatedSuffix
    case procMgrSpecCPTFormat
    case procMgrSpecCPTRefused
    case procMgrStoreRefusedHeading
    case procMgrRefusalPrefix
    case procMgrNameField
    case procMgrSynonymsField
    case procMgrSynonymsHint
    case procMgrRegionField
    case procMgrLateralityField
    case procMgrLateralityNone
    case procMgrLateralityOptional
    case procMgrLateralityRequired
    case procMgrImplantToggle
    case procMgrTourniquetToggle
    case procMgrCPTField
    case procMgrCPTHint
    case procMgrSaveButton
    case procMgrCancelButton
    // Practice settings (mission 4.1 — Settings ▸ Practice)
    case settingsPracticeTab
    case practiceIntro
    case practiceProfileHeading
    case practiceProfileNameField
    case practiceProfileContactField
    case practiceProfileSaveButton
    case practiceRosterHeading
    case practiceRosterNote
    case practiceRosterEmpty
    case practiceRosterNameField
    case practiceRosterRoleField
    case practiceRoleAdmin
    case practiceRoleSurgeon
    case practiceRosterAddButton
    case practiceRosterRemoveButton
    case practiceStoreRefusedHeading
    case practiceRefusalPrefix
    // Data lifecycle (mission 4.4 — Settings ▸ Data + File ▸ Back Up)
    case settingsDataTab
    case dataIntro
    case dataBackupSection
    case dataBackupButton
    case dataBackupLastFormat
    case dataBackupNoneYet
    case dataBackupCountFormat
    case dataRestoreSection
    case dataRestorePickLabel
    case dataRestoreButton
    case dataRestoreConfirmTitle
    case dataRestoreConfirmMessage
    case dataRestoreConfirmButton
    case dataRetentionSection
    case dataRetentionOffNote
    case dataRetentionEnableToggle
    case dataRetentionAutoArchiveFormat
    case dataRetentionPurgeFormat
    case dataRetentionDaysUnit
    case dataRetentionFactsNote
    case dataRetentionSaveButton
    case dataRetentionSavedNote
    case dataWipeSection
    case dataWipeCasePickerLabel
    case dataWipeCaseButton
    case dataWipeCaseConfirmTitle
    case dataWipeCaseConfirmMessage
    case dataWipeStoreButton
    case dataWipeStoreConfirmTitle
    case dataWipeStoreConfirmMessage
    case dataWipeHonestyNote
    case dataNoticePrefix
    case menuBackUpCaseStore
    // Licensing (mission 4.3 — Settings ▸ License + first-use EULA sheet)
    case settingsLicenseTab
    case licenseIntro
    case licenseEntitlementHeading
    case licenseImportButton
    case licenseImportHint
    case licenseLocalOnlyNote
    case licenseSeatsHonestyNote
    case dataBackupsLocationFormat
    case dataRetentionRanFormat
    case menuDataSection
    case menuRestoreBackup
    case menuWipeStore
    case eulaSheetTitle
    case eulaSheetPreamble
    case eulaAcceptButton
    case eulaDeclineButton
    case eulaDeclinedSentence
    case eulaRecordFailedSentence
    case eulaTemplateVersionFormat
    // PHI Guardian (mission 5.1 — the scrub workspace: BEFORE/AFTER,
    // the candidate walk, surrogate editing, the decision trail)
    case phiguardTitle
    case phiguardIntro
    case phiguardEmpty
    case phiguardBeforeHeading
    case phiguardAfterHeading
    case phiguardWalkHeading
    case phiguardCandidateCounterFormat
    case phiguardPrevious
    case phiguardNext
    case phiguardNoCandidates
    case phiguardOriginalLabel
    case phiguardRenderedLabel
    case phiguardKindLabel
    case phiguardAcceptButton
    case phiguardRejectButton
    case phiguardAcceptedTag
    case phiguardRejectedTag
    case phiguardEditedTag
    case phiguardSurrogateFieldLabel
    case phiguardSurrogateApplyButton
    case phiguardSurrogateNote
    case phiguardPinnedNote
    case phiguardEditRefusedSentence
    case phiguardDecisionsHeading
    case phiguardNoDecisions
    case phiguardDecisionKept
    case phiguardDecisionRestored
    case phiguardDecisionEdited
    case phiguardSealFormat
    case phiguardReportHeading
    case phiguardOpenWorkspace
    case phiguardOpenHelp
    // Workspace dialogs
    case dialogDiscardForCaseTitle
    case dialogOpenCaseConfirm
    case dialogDiscardTitle
    case dialogCaseStoreRefused
    case dialogDiscardBody
    case dialogDiscardConfirm
    case dialogWorkspaceNotRestored
    case dialogAuditTitle
    case dialogAuditRepair
    case dialogExportFailed
    case dialogReleaseTitle
    case dialogReleaseConfirm
    // Menus
    case menuNewNote
    case menuNewCase
    case menuSaveDraft
    case menuLoadDemo
    case menuExportSection
    case menuExportText
    case menuExportPDF
    case menuPatientSheet
    case menuCopyNote
    case menuNoteMenu
    case menuBack
    case menuLanguage
    case menuEnglish
    case menuSpanish
    case languageEnglish
    case languageSpanish
    // NER link (mission 2.6): de-ID suggestions + operator artifact state
    case nerSuggestHeading
    case nerRulesFloorNote
    case nerFlaggedByRules
    case nerFlaggedByModel
    case nerAccept
    case nerAcceptHelp
    case nerModelNothingNew
    case nerModelSectionTitle
    case nerModelVerifiedLine
    case nerModelAbsentLine
    case nerModelMismatchLine
    case nerModelLoadFailedLine
    case nerModelPathCaption
    case nerModelPathLabel
    // Augmentation passes (mission 2.3): quarantined AI suggestions
    case augSuggestHeading
    case augQuarantineNote
    case augBoundaryBlockedTitle
    case augGetSuggestions
    case augGetSuggestionsHelp
    case augRunning
    case augNoticesHeading
    case augShowRawAnswer
    case augValidationTitle
    case augStrictnessLabel
    case augStrictnessStrict
    case augStrictnessLoose
    case augBudgetLabel
    case augValidationCaption
    case augPassFieldExtraction
    case augPassDiscrepancyCheck
    case augPassMissingFieldPrompt
    case augPassProsePolish
    case augCurrentLabel
    case augProposedLabel
    case augAccept
    case augAcceptHelp
    case augModelAssistedTag
    // Corpus Manager (mission 3.4 — Knowledge ▸ Manage Corpus)
    case knowledgeManageCorpus
    case corpusManagerTitle
    case corpusManagerIntro
    case corpusBundledHeading
    case corpusBundledLine
    case corpusImportedHeading
    case corpusImportedEmpty
    case corpusImportButton
    case corpusRemoveButton
    case corpusRemoveConfirmTitle
    case corpusRemoveConfirmMessage
    case corpusLicenseHeading
    case corpusLicensePlaceholder
    case corpusLicenseSaveButton
    case corpusUnverifiedBadge
    case corpusLicenseBadgeFormat
    case corpusSourceFormat
    case corpusAddedFormat
    case corpusSectionsFormat
    case corpusPastCitationsHeading
    case corpusPastCitationsEmpty
    case corpusPastCitationsNote
    case corpusImportRefusedTitle
    case corpusStoreRefusedTitle
    // Safety interlocks (mission 3.3): coding-step confirmation + sign-sheet checklist
    case interlockBilateralHeading
    case interlockBilateralNote
    case interlockConfirmSide
    case interlockConfirmSideHelp
    case interlockConfirmedPrefix
    case interlockClearConfirmation
    case interlockClearHelp
    case interlockUnconfirmedNote
    case interlockChecklistHeading
    case interlockChecklistNote
    case interlockChecklistToggle
    case interlockChecklistToggleHelp
    case interlockSignRefusedHeading
    // Coding workbench (mission 3.2): the coding step's own surface
    case workbenchTitle
    case reviewOpenWorkbench
    case workbenchSuggestionsHeading
    case workbenchModifierNote
    case workbenchWarningsHeading
    case workbenchWarningBilateral
    case workbenchWarningBundling
    case workbenchSearchPrompt
    case workbenchFavoritesNote
    case workbenchFavoriteToggle
    case workbenchFavoriteToggleHelp
    case workbenchNoApprovedCodes
    case workbenchApprovedCountFormat
    case workbenchExportClaimBundle
    case workbenchExportClaimBundleHelp
    case workbenchExportRefusedTitle
    // Plastic coding (PS-4): the workbench's plastic surgery section
    case plasticHeading
    case plasticNote
    case plasticShapeLabel
    case plasticShapeATT
    case plasticShapeMohs
    case plasticSizePrompt
    case plasticSitePrompt
    case plasticLateralityUndocumented
    case plasticSessionLabel
    case plasticSessionInitial
    case plasticSessionStaged
    case plasticSessionRepeat
    case plasticMethodLabel
    case plasticMethodLayeredRepair
    case plasticMethodGraft
    case plasticMethodFlap
    case plasticMethodGraftAndFlap
    case plasticRunButton
    case plasticRunHelp
    // Pre-op packet + post-op guardian (PS-5)
    case packetCommandTitle
    case packetSheetTitle
    case packetOrdersHeading
    case packetConsentHeading
    case packetInstructionsHeading
    case packetLanguageFormat
    case packetDraftBadge
    case packetSignedFormat
    case packetSignButton
    case packetExportButton
    case packetExportRefusedTitle
    case packetAssemblyRefusedTitle
    case packetProvenanceFormat
    case packetSurgeonPicker
    case packetNoSurgeonNotice
    case followUpHeading
    case followUpTouchpointDay1
    case followUpTouchpointWeek1
    case followUpTouchpointWeek6
    case followUpStateUpcoming
    case followUpStateDue
    case followUpStateOverdue
    case followUpStateAttested
    case followUpRecordButton
    case followUpDrainHeading
    case followUpEscalationHeading
    case followUpPhotoHeading
    case followUpShowOnlyNote
    case followUpNoSchedule
    case followUpDueChip
    case followUpOverdueChip
    // Admin Console (mission 4.2 — Settings ▸ Admin)
    case settingsAdminTab
    case adminConsoleIntro
    case adminHealthHeading
    case adminHealthVerifiedFormat
    case adminHealthFresh
    case adminHealthDamagedFormat
    case adminHealthFirstFindingLabel
    case adminHealthShowOnlyNote
    case adminStatsHeading
    case adminStatsTotalFormat
    case adminStatsModelCallsFormat
    case adminStatsExportsByDayHeading
    case adminStatsEmpty
    case adminViewerHeading
    case adminViewerEmpty
    case adminViewerNote
    case adminExportButton
    case adminExportHelp
    case adminExportDoneFormat
    case adminExportRefusedTitle
    case adminExportDoneTitle
    case adminRefreshButton
    case adminRefreshHelp
    case adminGateRefusedTitle
    // PS-3 — THE EYES: photo protocols + face de-ID.
    case photoClassBreast
    case photoClassRhinoplasty
    case photoClassFace
    case photoClassHand
    case photoAngleFrontal
    case photoAngleLeftOblique
    case photoAngleRightOblique
    case photoAngleLeftLateral
    case photoAngleRightLateral
    case photoAngleLeftProfile
    case photoAngleRightProfile
    case photoAngleBase
    case photoAngleBilateralDorsal
    case photoAngleBilateralPalmar
    case photoCaptureTitle
    case photoCaptureIntro
    case photoCaptureCaseLabel
    case photoCaptureProtocolLabel
    case photoCaptureNoCases
    case photoCaptureChecklistHeading
    case photoCaptureCapturedCountFormat
    case photoCaptureImportButton
    case photoCaptureImportHelp
    case photoCaptureCameraButton
    case photoCaptureCameraHelp
    case photoCaptureCameraRefused
    case photoCaptureStoreRefusedTitle
    case photoCaptureFiledFormat
    case photoCaptureDoneButton
    case phiguardWalkDocumentTab
    case phiguardWalkPhotosTab
    case phiguardPhotosTitle
    case phiguardPhotosIntro
    case phiguardPhotosCaseLabel
    case phiguardPhotosEmpty
    case phiguardPhotoFacesFormat
    case phiguardPhotoNoFaceSentence
    case phiguardPhotoNoFaceVerifyToggle
    case phiguardPhotoStyleLabel
    case phiguardPhotoMaskEyes
    case phiguardPhotoMaskFull
    case phiguardPhotoRestore
    case phiguardPhotoExportButton
    case phiguardPhotoExportHelp
    case phiguardPhotoExportRefusedTitle
    case phiguardPhotoExportDoneFormat
    // PS-2 — the device registry, the discrepancy re-reader, the recall query
    case devicesHeading
    case devicesIntro
    case devicesEmptyNote
    case devicesFrozenNote
    case devicesAddButton
    case devicesManufacturerField
    case devicesCatalogField
    case devicesSizeProfileField
    case devicesLotField
    case devicesSerialField
    case devicesSideField
    case devicesSideNone
    case devicesSiteField
    case devicesRereadHeading
    case devicesRereadButton
    case devicesRereadHelp
    case devicesRereadNote
    case adminRecallHeading
    case adminRecallIntro
    case adminRecallField
    case adminRecallButton
    case adminRecallHelp
    case adminRecallEmpty
    case adminRecallResultsFormat
    case menuDeviceReread
}

public enum AppChrome {
    public static func string(_ key: AppChromeKey, language: CommsLanguage) -> String {
        table(for: language)[key] ?? ""
    }

    static func table(for language: CommsLanguage) -> [AppChromeKey: String] {
        switch language {
        case .en: return english
        case .es: return spanish
        }
    }

    static var english: [AppChromeKey: String] {
        [
            .sidebarWorkspaceLabel: "Workspace",
            .stepDictate: "Dictate",
            .stepReview: "Review",
            .stepOutput: "Output",
            .indicatorCurrent: "current",
            .indicatorDone: "done",
            .indicatorNotStarted: "not started",
            .navBack: "Back",
            .navKnowledge: "Knowledge…",
            .forwardParse: "Parse → Review",
            .forwardGenerate: "Generate Note",
            .forwardDone: "Done",
            .blockedPrefix: "Note blocked.",
            .dictateTitle: "Dictation",
            .dictateStart: "Dictate…",
            .dictateStop: "Stop Dictation",
            .dictateMatchEmpty: "Start dictating, or load the synthetic sample.",
            .dictateMatchFound: "Library match",
            .dictateMatchNone: "No library match yet — name a procedure (for example \"breast aug\"), or pick one on the review screen.",
            .dictateNoTranscriptYet: "No transcription yet. If nothing appears while you speak, this Mac has no on-device speech model — enable Dictation once in System Settings ▸ Keyboard ▸ Dictation, then press Dictate again.",
            .dictateOpenDictationSettings: "Open Dictation Settings…",
            .clinicalEntitiesHeading: "Clinical entities (model-detected, for review)",
            .clinicalEntitiesNone: "None detected — or the model battery is not verified on this machine; the note fields above remain the note's truth.",
            .wizardTitle: "Welcome to Kestrel Surgical",
            .wizardSubtitle: "Four quick steps — then the workspace is yours.",
            .wizardLanguagePrompt: "Choose the app's language (patient documents get their own choice later).",
            .wizardIdentityPrompt: "Your name, for signing notes and records:",
            .wizardIdentityPlaceholder: "Dr. …",
            .wizardIdentityNote: "Recorded on this machine only. The practice roster (Settings ▸ Practice) holds the full team.",
            .wizardDictationPrompt: "Dictation check: can this Mac transcribe on-device?",
            .wizardDictationProbe: "Check dictation",
            .wizardDictationNote: "If not ready: enable Dictation once in System Settings (the button below opens it), then re-check.",
            .wizardDictationNotReady: "Not ready — enable Apple Dictation once, then re-check.",
            .wizardEnginePrompt: "AI assist check (optional): is a local engine answering at the pinned endpoint?",
            .wizardEngineProbe: "Test connection",
            .wizardEngineReachable: "Engine reachable — model assist is available.",
            .wizardEngineNote: "The app is fully functional without an engine; assist features simply stay off. Endpoint: http://127.0.0.1:8080/v1",
            .wizardBack: "Back",
            .wizardSkip: "Skip to end",
            .wizardNext: "Continue",
            .wizardDone: "Done",
            .helpManualButton: "Open the Operator Manual",
            .helpKnownIssuesButton: "Known Issues",
            .healthHeading: "System Health",
            .healthReprobe: "Re-probe",
            .healthEmpty: "Probing…",
            .laDoseTitle: "Local Anesthetic Dose Check",
            .laDoseDone: "Done",
            .laDoseInputs: "Inputs",
            .laDoseAgent: "Agent",
            .laDoseWeight: "Patient weight (kg)",
            .laDoseConcentration: "Concentration",
            .laDoseVolume: "Planned volume (mL)",
            .laDoseVerdict: "Verdict (published ceiling, computed live)",
            .laDoseRecord: "Record this check",
            .laDoseRecorded: "Recorded — the verdict is in the audit trail (content-free: agent, verdict, mg, ceiling).",
            .safetyTitle: "Safety Gates (PS-1)",
            .safetyVTETogglePrefix: "VTE factor:",
            .safetyNicotineStatus: "Nicotine status",
            .safetyDoseTool: "Dose Check…",
            .safetyNicotineNone: "none attested",
            .safetyNicotineCurrent: "current use",
            .safetyNicotineCessation: "cessation < 4 weeks",
            .dictateListening: "Listening — recognition is running on this Mac.",
            .dictatePause: "Pause",
            .dictateResume: "Resume",
            .dictatePausedStatus: "Paused — the microphone is muted; Resume continues the same dictation.",
            .dictateVoiceCommandHint: "Voice commands: “new paragraph”, “period”, “comma”, “stop dictation” — they punctuate and control, and never transcribe as text.",
            .dictateEditorHint: "Type, paste, or dictate on this Mac. Recognition and extraction are deterministic — the same text always parses the same way. Dictation runs entirely on-device; nothing is sent to any server.",
            .dictateParseButton: "Parse → Review",
            .loadDemoMenu: "Load Demo…",
            .classicSample: "Classic verbose sample (Dr. Synth)",
            .reviewNothingParsed: "Nothing parsed — go back and dictate first.",
            .fieldPreop: "Preoperative diagnosis",
            .fieldPostop: "Postoperative diagnosis",
            .fieldEBL: "EBL (mL)",
            .fieldTourniquet: "Tourniquet (minutes)",
            .fieldComplications: "Complications",
            .fieldDressing: "Dressing",
            .fieldDisposition: "Disposition",
            .fieldProcedure: "Procedure",
            .fieldChoose: "Choose…",
            .fieldLaterality: "Laterality",
            .sideLeft: "Left",
            .sideRight: "Right",
            .sideBilateral: "Bilateral",
            .lateralityRequiredNote: "Required for this procedure — the note refuses to build without a confirmed side.",
            .lateralityOptionalNote: "Optional — unset renders as \"Not documented\".",
            .lateralityNoneNote: "Not applicable to this procedure; a dictated side is dropped.",
            .lateralityNoProcedureNote: "Choose a procedure first — laterality is validated against the library.",
            .procedurePickerHint: "Choose the intended procedure from the \(ProcedureLibrary.all.count) library procedures",
            .reviewCPTHeading: "CPT suggestions",
            .reviewNoSuggestions: "No coding suggestions yet.",
            .reviewApprove: "Approve",
            .reviewApproveHelp: "Approve",
            .reviewNotePreview: "Note preview (live)",
            .outputNoteHeading: "Operative note",
            .outputNoteRefused: "The note refused to build — go back to Review.",
            .outputCodesHeading: "Approved CPT codes",
            .outputNoCodes: "None approved — codes are advisory and attach only when approved.",
            .outputTeachingHeading: "Teaching copy",
            .outputRiskGreen: "A · low risk",
            .outputRiskYellow: "B · replaced",
            .outputRiskOrange: "C · review needed",
            .outputRiskRed: "D · supervised export",
            .outputCopyNote: "Copy Note",
            .outputCopyTeaching: "Copy Teaching Copy",
            .outputPatientSheet: "Patient Sheet",
            .outputExportText: "Export .txt",
            .outputExportPDF: "Export PDF…",
            .casesTitle: "Cases",
            .casesSubtitle: "Encrypted on this Mac. Draft → Signed → Archived — the surgeon signs everything.",
            .casesBound: "Scribe bound to this case's draft",
            .casesNewCase: "New Case…",
            .casesSearchPlaceholder: "Search cases…",
            .casesEmpty: "No cases yet.",
            .casesNoMatch: "No cases match this search.",
            .casesCreateFirst: "Create the first case…",
            .statusDraft: "Draft",
            .statusSigned: "Signed",
            .statusArchived: "Archived",
            .actionOpenInScribe: "Open in Scribe",
            .actionSign: "Sign…",
            .actionView: "View",
            .actionArchive: "Archive",
            .actionHistory: "History…",
            .recoveryHeading: "Case store recovered",
            .recoveryDismiss: "Dismiss",
            .recoveryReplayedNote: "Recovered {n} journal entries after the last crash.",
            .recoveryTornNote: "One interrupted save was dropped mid-write (the crash window); everything before it was recovered.",
            .recoveryDamagedNote: "{n} damaged journal entries were skipped — they remain on disk, untouched.",
            .recoveryManifestRebuiltNote: "The case index was rebuilt from the encrypted case files.",
            .recoveryHealedNote: "{n} case statuses were healed to the records' truth.",
            .recoveryDroppedNote: "{n} index rows named missing files and were dropped; nothing else was touched.",
            .recoveryQuarantinedPrefix: "Quarantined (kept, not deleted)",
            .storeUnavailableTitle: "The case store is unavailable",
            .storeUnavailableBody: "The case-store encryption key could not be read from this Mac's Keychain, so no case data can be protected. Nothing was written.\n\nQuit and relaunch, or contact your operator — the store will not run unprotected.",
            .newCaseTitle: "New Case",
            .newCaseTitlePlaceholder: "Case title (e.g. \"Augmentation — room 2\")",
            .newCaseStartFrom: "Start from",
            .newCaseTemplatePreview: "Template preview:",
            .newCaseCaption: "The case is created as a draft, encrypted on this Mac, and the scribe opens bound to it.",
            .newCaseCreate: "Create & Open Scribe",
            .cancel: "Cancel",
            .signTitle: "Sign Case",
            .signBody: "will be frozen: the note is built by the deterministic core, your name and the content hash are recorded, and the case can no longer be edited.",
            .signSurgeonField: "Signing surgeon (required)",
            .signCaption: "If the note refuses to build from this case's dictation, signing is refused with the reason — the store never signs what the core will not stand behind.",
            .signButton: "Sign & Freeze",
            .historyTitle: "Version History",
            .historyCaption: "every change is a version; restoring appends, it never destroys.",
            .historySelectHint: "Select a version to preview its dictation.",
            .historyRestore: "Restore This Version",
            .historyRestoreFrozenHelp: "Signed and archived cases are frozen — restore is draft-only",
            .historyVersionsSuffix: "versions · restoring appends a new version",
            .historyCharacters: "characters",
            .whyCreated: "Case created",
            .whyAutosave: "Autosave",
            .whyManual: "Manual save",
            .whyRestore: "Restore",
            .whySign: "Signed",
            .detailDictation: "Dictation",
            .detailSignedNote: "Signed note",
            .detailSignature: "Signature",
            .detailSignedBy: "Signed by",
            .detailContentHash: "Content SHA-256",
            .close: "Close",
            .knowledgeTitle: "Knowledge base",
            .knowledgeSubtitle: "Patient-education answers quoted verbatim from the bundled documents. When the corpus cannot support an answer, Kestrel says so instead of guessing.",
            .knowledgeAskPlaceholder: "Ask a recovery, activity, wound-care, or warning-sign question…",
            .knowledgeAsk: "Ask",
            .knowledgeCitations: "Citations — quoted verbatim",
            .knowledgeAbstained: "No cited answer — Kestrel abstains",
            .knowledgeAbstainCaption: "Abstention is the designed answer for questions the bundled corpus cannot support with citations.",
            .knowledgeTryThese: "Try one of these",
            .knowledgeSelectHint: "Ask a question above — answers quote the bundled patient-education corpus word for word, with citations.",
            .knowledgeFooter: "Deterministic and offline: the same question yields the same answer every time. Educational content only — it never replaces your surgical team's guidance.",
            .commsLanguage: "Language",
            .commsCopy: "Copy",
            .commsExport: "Export .txt",
            .commsDone: "Done",
            .commsExportFailed: "Export failed",
            .helpTitle: "Kestrel Surgical Help",
            .helpSubtitle: "Plain-language answers, offline. Everything here describes deterministic, on-this-Mac behavior.",
            .helpLanguage: "Help language",
            .settingsInference: "Inference",
            .settingsEndpointCaption: "Local endpoint for verification passes only",
            .settingsLoopbackGood: "Local only — nothing leaves this Mac",
            .settingsLoopbackBad: "Not a loopback address — local-only posture",
            .settingsEndpointField: "Endpoint",
            .settingsSave: "Save",
            .settingsSaveHelp: "Validate and store the endpoint",
            .settingsTesting: "Testing…",
            .settingsTestButton: "Test Connection",
            .settingsSaved: "Saved.",
            .settingsNoContact: "No server is contacted until you test.",
            .settingsContacting: "Contacting the endpoint…",
            .settingsReset: "Reset to Default",
            .settingsResetHelp: "Return to the default loopback endpoint",
            .settingsBodyOne: "This endpoint is used only for verification passes against an OpenAI-compatible server you run locally (ADR-003 §4: protocol-level, never a build-time dependency). Operative notes, CPT suggestions, and knowledge-base answers are produced entirely by the deterministic core on this Mac — none of them call a model, and none of them change when this endpoint is unreachable.",
            .settingsBodyTwo: "There are no cloud options, and the field enforces it: only loopback addresses on this Mac (localhost, 127.x.x.x, ::1) can be saved — anything else is refused. Local servers need no API key — none is stored.",
            .settingsReachableModels: "Reachable — the server lists model(s) at",
            .settingsReachable: "Reachable at",
            .settingsConsentTitle: "Model-Call Consent",
            .settingsConsentCaption: "No request leaves this Mac without recorded consent. Withdraw it at any time; every model call stops.",
            .settingsConsentGranted: "Granted — model calls may proceed.",
            .settingsConsentAbsent: "Not granted — no model call will be made.",
            .settingsConsentGrant: "Grant Consent",
            .settingsConsentGrantHelp: "Record consent for calls to the local endpoint",
            .settingsConsentWithdraw: "Withdraw",
            .settingsConsentWithdrawHelp: "Withdraw consent — all future model calls are blocked",
            .settingsModelsTab: "Models",
            .settingsInferenceTab: "Inference",
            .modelsIntro: "Local model artifacts, managed with your say-so: nothing downloads until you click Download, downloads are verified against a pinned SHA-256 before anything is installed, and a corrupt artifact is refused — never repaired. These are artifacts for a local OpenAI-compatible server or this app's own NER module; no model runs inside Kestrel Surgical, and nothing here sends patient data anywhere.",
            .modelsDownloadButton: "Download",
            .modelsStateAbsent: "Not downloaded",
            .modelsStateDownloading: "Downloading…",
            .modelsStateVerifying: "Verifying…",
            .modelsStateVerifiedReady: "Verified — ready",
            .modelsStateCorruptRefusedPrefix: "Refused:",
            .modelsPathNote: "Artifacts install to %@ — place verified files there manually if you prefer; they are judged by their digests alone.",
            .modelsBadgeHeading: "Gate status",
            .modelsSpecFormat: "%1$@ · %2$@ M parameters · %3$@ on disk · %4$@ context · license %5$@",
            .modelsSpecFormatNoContext: "%1$@ · %2$@ M parameters · %3$@ on disk · license %4$@",
            .settingsProceduresTab: "Procedures",
            .procMgrIntro: "This practice's own procedures, sealed with the case store's encryption: the fifty built-ins stay immutable; everything here is practice-authored and versioned — edits append, nothing is destroyed — and a practice procedure flows through parse, note, and coding exactly like a built-in.",
            .procMgrBuiltInNote: "Built-ins cannot be edited here — the fifty-procedure library is the product's check-pinned data.",
            .procMgrEmpty: "No practice procedures yet. Add one and it flows through parse, note, and coding like a built-in.",
            .procMgrAddButton: "Add Procedure",
            .procMgrImportButton: "Import JSON…",
            .procMgrExportButton: "Export JSON…",
            .procMgrEditButton: "Edit",
            .procMgrDeprecateButton: "Deprecate",
            .procMgrDeprecatedBadge: "Deprecated — hidden from new cases; existing cases stay intact.",
            .procMgrHistoryHeading: "Version history",
            .procMgrVersionFormat: "v%1$ld — %2$@ — %3$@",
            .procMgrVersionDeprecatedSuffix: "(deprecated at this version)",
            .procMgrSpecCPTFormat: "CPT %@",
            .procMgrSpecCPTRefused: "No single CPT — coding refuses rather than guess.",
            .procMgrStoreRefusedHeading: "Procedure store refused",
            .procMgrRefusalPrefix: "Refused:",
            .procMgrNameField: "Name",
            .procMgrSynonymsField: "Synonyms",
            .procMgrSynonymsHint: "Comma-separated; the parser recognizes each one like a built-in's synonym.",
            .procMgrRegionField: "Body region",
            .procMgrLateralityField: "Laterality",
            .procMgrLateralityNone: "Not side-specific",
            .procMgrLateralityOptional: "Side optional",
            .procMgrLateralityRequired: "Side required",
            .procMgrImplantToggle: "Requires implant fields",
            .procMgrTourniquetToggle: "Requires tourniquet field",
            .procMgrCPTField: "CPT code",
            .procMgrCPTHint: "Leave empty when no single code is honest — coding refuses rather than guess.",
            .procMgrSaveButton: "Save",
            .procMgrCancelButton: "Cancel",
            .settingsPracticeTab: "Practice",
            .practiceIntro: "This practice's operational identity — the profile and the surgeon roster — sealed with the case store's encryption discipline.",
            .practiceProfileHeading: "Practice profile",
            .practiceProfileNameField: "Practice name",
            .practiceProfileContactField: "Contact",
            .practiceProfileSaveButton: "Save Profile",
            .practiceRosterHeading: "Surgeon roster",
            .practiceRosterNote: "Every rostered surgeon's name is scrubbed from teaching copy by the de-identifier — the roster widens de-identification coverage, never narrows it.",
            .practiceRosterEmpty: "No surgeons on the roster yet. Add one and their name is scrubbed from teaching copy from then on.",
            .practiceRosterNameField: "Surgeon name",
            .practiceRosterRoleField: "Role",
            .practiceRoleAdmin: "Admin",
            .practiceRoleSurgeon: "Surgeon",
            .practiceRosterAddButton: "Add Surgeon",
            .practiceRosterRemoveButton: "Remove",
            .practiceStoreRefusedHeading: "Practice store refused",
            .practiceRefusalPrefix: "Refused:",
            .settingsDataTab: "Data",
            .dataIntro: "The case store's data lifecycle: sealed backups, all-or-nothing restore, secure wipe, and retention — every destructive action here is yours to initiate, and every one is written to the audit trail.",
            .dataBackupSection: "Back up",
            .dataBackupButton: "Back Up Case Store Now",
            .dataBackupLastFormat: "Last backup: %@",
            .dataBackupNoneYet: "No backups yet.",
            .dataBackupCountFormat: "%1$ld files · %2$ld bytes",
            .dataRestoreSection: "Restore",
            .dataRestorePickLabel: "Sealed backups, newest first",
            .dataRestoreButton: "Restore…",
            .dataRestoreConfirmTitle: "Restore this backup?",
            .dataRestoreConfirmMessage: "Restore replaces the ENTIRE case store with the backup's contents — it never merges. A safety copy of the current state is kept beside the backups. A corrupt or torn backup refuses and changes nothing.",
            .dataRestoreConfirmButton: "Restore All-or-Nothing",
            .dataRetentionSection: "Retention",
            .dataRetentionOffNote: "Retention is OFF by default. Nothing archives and nothing deletes until you explicitly enable it here.",
            .dataRetentionEnableToggle: "Enable retention",
            .dataRetentionAutoArchiveFormat: "Auto-archive signed cases after %ld days",
            .dataRetentionPurgeFormat: "Purge archived cases after %ld days",
            .dataRetentionDaysUnit: "days",
            .dataRetentionFactsNote: "Expiry is computed from the store's manifest facts only (status and last update). A purged case is securely wiped, and every retention run is audited.",
            .dataRetentionSaveButton: "Save Retention Policy",
            .dataRetentionSavedNote: "Retention policy saved.",
            .dataWipeSection: "Secure wipe",
            .dataWipeCasePickerLabel: "Case to delete",
            .dataWipeCaseButton: "Delete Case…",
            .dataWipeCaseConfirmTitle: "Securely delete this case?",
            .dataWipeCaseConfirmMessage: "The case and its version history are overwritten in place and then removed. This cannot be undone.",
            .dataWipeStoreButton: "Securely Wipe Entire Case Store…",
            .dataWipeStoreConfirmTitle: "Wipe the ENTIRE case store?",
            .dataWipeStoreConfirmMessage: "Every case, journal, and template is overwritten in place and then removed — back up first if any of it must survive. This cannot be undone.",
            .dataWipeHonestyNote: "Wipe honesty: files are overwritten with three fsynced passes before removal. On SSD storage, wear-leveling means no software can guarantee every physical cell is rewritten — FileVault volume encryption is the real at-rest control, and this product states that plainly rather than promising more.",
            .dataNoticePrefix: "Data lifecycle:",
            .menuBackUpCaseStore: "Back Up Case Store",
            .settingsLicenseTab: "License",
            .licenseIntro: "This Mac's license: import the two-line license file issued to your practice and the entitlement it grants shows below, honestly. An absent, invalid, or expired license never blocks clinical work — the app runs in trial-equivalent mode.",
            .licenseEntitlementHeading: "Entitlement",
            .licenseImportButton: "Choose License File…",
            .licenseImportHint: "A license file is two lines: the JSON claims, then the signature — issued by Northlatch Labs with the production or the pilot signing key.",
            .licenseLocalOnlyNote: "Validation is offline and local-only: the file stays on this Mac, no server is contacted, and no network is used anywhere in licensing.",
            .licenseSeatsHonestyNote: "Seats are licensed honestly, not enforced: this product has no multi-user infrastructure yet, so the count is displayed exactly as signed and nothing more is claimed.",
            .dataBackupsLocationFormat: "Backups are sealed, verified, and listed from %@",
            .dataRetentionRanFormat: "Retention ran: %1$ld case(s) auto-archived, %2$ld case(s) purged.",
            .menuDataSection: "Data",
            .menuRestoreBackup: "Restore Backup…",
            .menuWipeStore: "Securely Wipe Case Store…",
            .eulaSheetTitle: "End User License Agreement",
            .eulaSheetPreamble: "Kestrel Surgical is used under the EULA summarized below, rendered faithfully from the shipped template. Acceptance is recorded on this Mac before first clinical use — by name, version, and time — and the full text ships with the documentation.",
            .eulaAcceptButton: "Accept",
            .eulaDeclineButton: "Decline",
            .eulaDeclinedSentence: "Clinical use requires acceptance of these terms. You can accept now or quit the app — nothing is assumed.",
            .eulaTemplateVersionFormat: "Template version %1$@ — %2$@",
            .eulaRecordFailedSentence: "The acceptance could not be recorded on this Mac — nothing was assumed. Try accepting again, or quit.",
            .phiguardTitle: "PHI Guardian",
            .phiguardIntro: "The scrub workspace: your dictation on the left, the de-identified AFTER on the right, one candidate at a time. Accept keeps the core's replacement, reject restores the original, and a value surrogate can be re-authored. Every decision is recorded and the artifact seals deterministically — nothing changes silently.",
            .phiguardEmpty: "There is no dictation to walk yet. Dictate or open a case first — the Guardian walks the document the teaching copy is built from.",
            .phiguardBeforeHeading: "BEFORE — the dictation",
            .phiguardAfterHeading: "AFTER — walked",
            .phiguardWalkHeading: "The walk",
            .phiguardCandidateCounterFormat: "Candidate %1$d of %2$d",
            .phiguardPrevious: "Previous",
            .phiguardNext: "Next",
            .phiguardNoCandidates: "The core found nothing to scrub in this document — there is no candidate to walk.",
            .phiguardOriginalLabel: "Original:",
            .phiguardRenderedLabel: "Rendering:",
            .phiguardKindLabel: "Class:",
            .phiguardAcceptButton: "Accept",
            .phiguardRejectButton: "Reject — restore original",
            .phiguardAcceptedTag: "accepted",
            .phiguardRejectedTag: "rejected — original restored",
            .phiguardEditedTag: "surrogate edited",
            .phiguardSurrogateFieldLabel: "Surrogate value",
            .phiguardSurrogateApplyButton: "Apply surrogate",
            .phiguardSurrogateNote: "This candidate renders a value surrogate — a deterministic fake from the core. You may re-author it; keep it fictional (reserved ranges, a made-up name), never real PHI. The applied edit re-seals the artifact deterministically.",
            .phiguardPinnedNote: "This candidate's rendering is pinned by the core's rules (a label, a shifted date, a truncated ZIP) — document-wide consistency is the contract, so it is not editable here.",
            .phiguardEditRefusedSentence: "The edit was refused: the field is empty, or this candidate's rendering is pinned by the core's rules. Nothing was recorded and nothing changed.",
            .phiguardDecisionsHeading: "Decision trail — every decision recorded",
            .phiguardNoDecisions: "No decisions yet — the AFTER is the core's own scrub, untouched.",
            .phiguardDecisionKept: "accepted",
            .phiguardDecisionRestored: "rejected — original restored",
            .phiguardDecisionEdited: "surrogate edited",
            .phiguardSealFormat: "Seal (deterministic — replay re-produces it): %@",
            .phiguardReportHeading: "Core report",
            .phiguardOpenWorkspace: "Open in PHI Guardian…",
            .phiguardOpenHelp: "Open the scrub workspace: walk this dictation candidate-by-candidate before it leaves the machine.",
            .dialogDiscardForCaseTitle: "Open this case and discard the unsaved dictation?",
            .dialogOpenCaseConfirm: "Discard Dictation & Open Case",
            .dialogDiscardTitle: "Discard this note and start a new one?",
            .dialogDiscardBody: "The dictation, parse, and code approvals on screen exist only in this window — nothing has been saved. Clearing them cannot be undone.",
            .dialogDiscardConfirm: "Discard Note & Start New",
            .dialogWorkspaceNotRestored: "Workspace state not restored",
            .dialogAuditTitle: "Audit log needs attention",
            .dialogAuditRepair: "Repair Interrupted Write",
            .dialogCaseStoreRefused: "Case store refused",
            .dialogExportFailed: "Export failed",
            .dialogReleaseTitle: "Release teaching copy?",
            .dialogReleaseConfirm: "Acknowledge & Continue",
            .menuNewNote: "New Note",
            .menuNewCase: "New Case…",
            .menuSaveDraft: "Save Draft",
            .menuLoadDemo: "Load Demo",
            .menuExportSection: "Export",
            .menuExportText: "Export Note As Text…",
            .menuExportPDF: "Export PDF…",
            .menuPatientSheet: "Patient Sheet…",
            .menuCopyNote: "Copy Note",
            .menuNoteMenu: "Note",
            .menuBack: "Back",
            .menuLanguage: "Language",
            .menuEnglish: "English",
            .menuSpanish: "Español",
            .languageEnglish: "English",
            .languageSpanish: "Español",
            // NER link (mission 2.6)
            .nerSuggestHeading: "De-ID suggestions",
            .nerRulesFloorNote: "Rules findings always apply. A model candidate enters the teaching copy only when you accept it.",
            .nerFlaggedByRules: "Rules",
            .nerFlaggedByModel: "Model",
            .nerAccept: "Accept",
            .nerAcceptHelp: "Include this model candidate in the teaching-copy scrub",
            .nerModelNothingNew: "The model found nothing the rules missed.",
            .nerModelSectionTitle: "Neural NER model",
            .nerModelVerifiedLine: "Installed — fingerprint verified (SHA-256).",
            .nerModelAbsentLine: "Not installed — rules-only protection is fully active.",
            .nerModelMismatchLine: "Installed, but the fingerprint does not match the pinned hash — the model will not load. Rules-only protection is fully active.",
            .nerModelLoadFailedLine: "Installed and verified, but the runtime refused to load it — rules-only protection is fully active.",
            .nerModelPathCaption: "The operator installs this model by hand per OPERATOR-MANUAL §7. The app never downloads it.",
            .nerModelPathLabel: "Artifact path",
            // Augmentation passes (mission 2.3)
            .augSuggestHeading: "AI suggestions (quarantined)",
            .augQuarantineNote: "Nothing enters the note until you accept it. Unaccepted or rejected suggestions never touch the note.",
            .augBoundaryBlockedTitle: "Release blocked — resolve the AI suggestions first",
            .augGetSuggestions: "Get AI Suggestions",
            .augGetSuggestionsHelp: "Ask the local endpoint for quarantined field suggestions",
            .augRunning: "Asking the local endpoint…",
            .augNoticesHeading: "Model status",
            .augShowRawAnswer: "Show the model's raw answer",
            .augValidationTitle: "AI answer validation",
            .augStrictnessLabel: "Validation",
            .augStrictnessStrict: "Strict (original)",
            .augStrictnessLoose: "Loose (keep good lines)",
            .augBudgetLabel: "Answer budget",
            .augValidationCaption: "Strict: one defective entry discards the whole answer — the shipped default. Loose: unusable entries are skipped, the good ones stay for your Accept/Reject. The budget is how many seconds the app waits for the model before giving up (45 s shipped; raise it for large models on CPU).",
            .augPassFieldExtraction: "Field extraction",
            .augPassDiscrepancyCheck: "Dictation check",
            .augPassMissingFieldPrompt: "Missing fields",
            .augPassProsePolish: "Prose polish",
            .augCurrentLabel: "Current",
            .augProposedLabel: "Proposed",
            .augAccept: "Accept",
            .augAcceptHelp: "Accept this suggestion into the note through the override trail",
            .augModelAssistedTag: "Model-assisted",
            .knowledgeManageCorpus: "Manage Corpus…",
            .corpusManagerTitle: "Corpus Manager",
            .corpusManagerIntro: "Import a local PDF or Markdown file and it becomes a citable document of the knowledge base. Everything is parsed on this Mac — nothing is ever fetched from the network. A document without a license declaration imports anyway and is badged License unverified: honesty, never a block.",
            .corpusBundledHeading: "Bundled corpus",
            .corpusBundledLine: "Bundled patient-education documents: %@ — product-authored, always present.",
            .corpusImportedHeading: "Imported documents",
            .corpusImportedEmpty: "No imported documents yet. Choose Import… to add a local PDF or Markdown file.",
            .corpusImportButton: "Import…",
            .corpusRemoveButton: "Remove",
            .corpusRemoveConfirmTitle: "Remove this document?",
            .corpusRemoveConfirmMessage: "“%@” stops being retrievable. Citations already given for it stay complete.",
            .corpusLicenseHeading: "License declaration",
            .corpusLicensePlaceholder: "e.g. CC BY 4.0, internal use only, public domain",
            .corpusLicenseSaveButton: "Save License",
            .corpusUnverifiedBadge: "License unverified",
            .corpusLicenseBadgeFormat: "License: %@",
            .corpusSourceFormat: "Source: %@",
            .corpusAddedFormat: "Added: %@",
            .corpusSectionsFormat: "Sections: %@",
            .corpusPastCitationsHeading: "Past citations",
            .corpusPastCitationsEmpty: "No answer has cited a document yet.",
            // Coding workbench (mission 3.2)
            .workbenchTitle: "Coding workbench",
            .reviewOpenWorkbench: "Coding workbench…",
            .workbenchSuggestionsHeading: "The engine's suggested codes",
            .workbenchModifierNote: "Every modifier renders as the sentence the engine applied — the why, not just the code.",
            .workbenchWarningsHeading: "Warnings",
            .workbenchWarningBilateral: "Bilateral",
            .workbenchWarningBundling: "Bundling",
            .workbenchSearchPrompt: "Search procedures and CPT codes",
            .workbenchFavoritesNote: "Favorites first — kept on this Mac only, never patient data.",
            .workbenchFavoriteToggle: "Favorite",
            .workbenchFavoriteToggleHelp: "Pin or unpin this procedure at the top of search",
            .workbenchNoApprovedCodes: "No codes approved yet — approve at least one suggestion to export.",
            .workbenchApprovedCountFormat: "Approved codes: %d",
            .workbenchExportClaimBundle: "Export claim bundle…",
            .workbenchExportClaimBundleHelp: "Export the approved codes with their rationale as an audited claim bundle",
            .workbenchExportRefusedTitle: "Export refused",
            // Plastic coding (PS-4)
            .plasticHeading: "Plastic surgery coding",
            .plasticNote: "Plastic shapes code with the rule sentence beside every code — the why, visible; ambiguity refuses by name instead of guessing.",
            .plasticShapeLabel: "Shape",
            .plasticShapeATT: "Adjacent tissue transfer (14000-series ladder)",
            .plasticShapeMohs: "Mohs defect reconstruction",
            .plasticSizePrompt: "Defect size in cm² (e.g. 8.0)",
            .plasticSitePrompt: "Defect site as documented (e.g. nose, cheek, forearm, hand)",
            .plasticLateralityUndocumented: "Not documented",
            .plasticSessionLabel: "Session",
            .plasticSessionInitial: "Initial",
            .plasticSessionStaged: "Staged (sequential excision)",
            .plasticSessionRepeat: "Repeat, same session",
            .plasticMethodLabel: "Documented repair method",
            .plasticMethodLayeredRepair: "Layered repair",
            .plasticMethodGraft: "Graft",
            .plasticMethodFlap: "Flap",
            .plasticMethodGraftAndFlap: "Graft and flap (both documented)",
            .plasticRunButton: "Suggest plastic codes",
            .plasticRunHelp: "Run the deterministic plastic engine over the documented facts; every refusal states exactly what to resolve",
            // Pre-op packet + post-op guardian (PS-5)
            .packetCommandTitle: "Assemble pre-op packet…",
            .packetSheetTitle: "Pre-op packet",
            .packetOrdersHeading: "Pre-op orders (draft — practice-editable)",
            .packetConsentHeading: "Consent draft",
            .packetInstructionsHeading: "Patient instruction sheet",
            .packetLanguageFormat: "Patient language: %1$@",
            .packetDraftBadge: "DRAFT — unsigned",
            .packetSignedFormat: "Signed by %1$@",
            .packetSignButton: "Sign packet",
            .packetExportButton: "Export signed packet…",
            .packetExportRefusedTitle: "Export refused — packet unsigned",
            .packetAssemblyRefusedTitle: "Packet assembly refused",
            .packetProvenanceFormat: "Provenance: %1$@",
            .packetSurgeonPicker: "Signing surgeon",
            .packetNoSurgeonNotice: "No rostered surgeon to sign — add surgeons in Settings ▸ Practice first. The packet stays a draft.",
            .followUpHeading: "Post-op follow-up",
            .followUpTouchpointDay1: "Day 1",
            .followUpTouchpointWeek1: "1 week",
            .followUpTouchpointWeek6: "6 weeks",
            .followUpStateUpcoming: "Upcoming",
            .followUpStateDue: "Due",
            .followUpStateOverdue: "Overdue",
            .followUpStateAttested: "Done",
            .followUpRecordButton: "Record done",
            .followUpDrainHeading: "Drain-removal trigger",
            .followUpEscalationHeading: "Red-flag discussion prompts (record the discussion — never a diagnosis)",
            .followUpPhotoHeading: "Photo-diary prompt",
            .followUpShowOnlyNote: "Show-only: overdue is a state, never an alarm — nothing schedules itself; each touchpoint is recorded when the surgeon confirms it.",
            .followUpNoSchedule: "No follow-up schedule for this case's procedure.",
            .followUpDueChip: "Follow-up due",
            .followUpOverdueChip: "Follow-up overdue",
            .corpusPastCitationsNote: "These citations stay complete even if their document is later removed.",
            .corpusImportRefusedTitle: "Import refused",
            .corpusStoreRefusedTitle: "Corpus store refused",
            // Safety interlocks (mission 3.3)
            .interlockBilateralHeading: "Bilateral confirmation",
            .interlockBilateralNote: "The codes for this case imply bilateral surgery. Confirm the operative side explicitly here, at the coding step — an unconfirmed bilateral case cannot be signed.",
            .interlockConfirmSide: "Confirm Side",
            .interlockConfirmSideHelp: "Record the explicit left/right/bilateral confirmation at the coding step",
            .interlockConfirmedPrefix: "Confirmed",
            .interlockClearConfirmation: "Clear",
            .interlockClearHelp: "Remove the recorded laterality confirmation",
            .interlockUnconfirmedNote: "Not confirmed — signing stays blocked until the side is confirmed explicitly.",
            .interlockChecklistHeading: "Never-events checklist",
            .interlockChecklistNote: "Review every never-event before signing. An unchecked never-event blocks the signature.",
            .interlockChecklistToggle: "Reviewed",
            .interlockChecklistToggleHelp: "Mark this never-event reviewed",
            .interlockSignRefusedHeading: "Signing refused",
            // Admin Console (mission 4.2)
            .settingsAdminTab: "Admin",
            .adminConsoleIntro: "The practice's audit chain, as the store itself proves it: a live viewer of every entry, the chain's health, usage derived from the trail's own labels and counts, and a compliance bundle for evidence. This console shows — it never repairs and never appends; the one write it performs is the compliance export, which lands in the trail itself.",
            .adminHealthHeading: "Chain health",
            .adminHealthVerifiedFormat: "Verified — %1$ld entries · head %2$@",
            .adminHealthFresh: "Fresh — no entries yet; the chain has never been written.",
            .adminHealthDamagedFormat: "Damaged — %1$ld finding(s).",
            .adminHealthFirstFindingLabel: "First finding",
            .adminHealthShowOnlyNote: "Show-only: this console never repairs and never appends to the chain.",
            .adminStatsHeading: "Usage — labels and counts only",
            .adminStatsTotalFormat: "Audit entries: %1$ld",
            .adminStatsModelCallsFormat: "Model calls: %1$ld",
            .adminStatsExportsByDayHeading: "Exports by day (UTC)",
            .adminStatsEmpty: "No entries yet — usage appears here once the trail records events.",
            .adminViewerHeading: "Audit trail",
            .adminViewerEmpty: "The trail holds no entries.",
            .adminViewerNote: "Timestamps are UTC; details are the trail's own labels and counts, verbatim.",
            .adminExportButton: "Export Compliance Bundle…",
            .adminExportHelp: "Write the verified chain, the manifest facts, and the usage summary as txt files — the export itself is audited",
            .adminExportDoneFormat: "Bundle written — %1$ld files at %2$@. The export itself is recorded in the audit trail (exportPerformed).",
            .adminExportDoneTitle: "Compliance bundle written",
            .adminExportRefusedTitle: "Compliance export refused",
            .adminRefreshButton: "Refresh",
            .adminRefreshHelp: "Re-read the audit store and re-verify the chain",
            .adminGateRefusedTitle: "Admin console locked",
            .photoClassBreast: "Breast",
            .photoClassRhinoplasty: "Rhinoplasty",
            .photoClassFace: "Face",
            .photoClassHand: "Hand",
            .photoAngleFrontal: "Frontal",
            .photoAngleLeftOblique: "Left oblique",
            .photoAngleRightOblique: "Right oblique",
            .photoAngleLeftLateral: "Left lateral",
            .photoAngleRightLateral: "Right lateral",
            .photoAngleLeftProfile: "Left profile",
            .photoAngleRightProfile: "Right profile",
            .photoAngleBase: "Base",
            .photoAngleBilateralDorsal: "Bilateral dorsal",
            .photoAngleBilateralPalmar: "Bilateral palmar",
            .photoCaptureTitle: "Standardized Photo Capture",
            .photoCaptureIntro: "Photos are filed under this case's encrypted custody, as de-identified files (angle code + timestamp) that never leave the case directory. Standardized angles make the record complete and comparable.",
            .photoCaptureCaseLabel: "Case",
            .photoCaptureProtocolLabel: "Photo protocol",
            .photoCaptureNoCases: "No case is open. Photos are filed per case — open or create a case first; nothing was captured.",
            .photoCaptureChecklistHeading: "Angle checklist",
            .photoCaptureCapturedCountFormat: "%ld captured",
            .photoCaptureImportButton: "Import Files…",
            .photoCaptureImportHelp: "Import one or more photos for this angle from local files — they land under the case's encrypted photo custody",
            .photoCaptureCameraButton: "Capture from Camera",
            .photoCaptureCameraHelp: "Take this angle's photo with the camera (on-device still capture; requires camera access)",
            .photoCaptureCameraRefused: "Camera access was not granted. Nothing was captured — import files instead, or grant camera access in System Settings.",
            .photoCaptureStoreRefusedTitle: "Photo filing refused",
            .photoCaptureFiledFormat: "%ld photo(s) filed under this case's custody — recorded in the audit trail as a count only, never as content.",
            .photoCaptureDoneButton: "Done",
            .phiguardWalkDocumentTab: "Document",
            .phiguardWalkPhotosTab: "Photos",
            .phiguardPhotosTitle: "Photo de-identification walk",
            .phiguardPhotosIntro: "Faces are PHI. Detection runs on this Mac (Apple Vision, on-device); nothing exports without the walk when faces are present, and a detection miss asks you to verify manually — never a silent pass.",
            .phiguardPhotosCaseLabel: "Case",
            .phiguardPhotosEmpty: "No photos are filed under this case yet. File them from the Cases surface (Photos…) or the capture sheet.",
            .phiguardPhotoFacesFormat: "%ld face(s) detected",
            .phiguardPhotoNoFaceSentence: "No face detected — verify manually.",
            .phiguardPhotoNoFaceVerifyToggle: "Verified — no face present",
            .phiguardPhotoStyleLabel: "Masking style",
            .phiguardPhotoMaskEyes: "Eyes-only band",
            .phiguardPhotoMaskFull: "Full-face pixelation",
            .phiguardPhotoRestore: "Keep original (no mask)",
            .phiguardPhotoExportButton: "Export De-identified Copy…",
            .phiguardPhotoExportHelp: "Export this photo through the walk gate — masked per your decision, or the untouched original after Keep original",
            .phiguardPhotoExportRefusedTitle: "Photo export refused",
            .phiguardPhotoExportDoneFormat: "De-identified copy written — %ld bytes. The export is not filed under the case; it left through the save panel you approved.",
            // PS-2 — the device registry, the discrepancy re-reader, the recall query
            .devicesHeading: "Implanted devices",
            .devicesIntro: "Every device row rides the note's structured device fields — editable until the signature, frozen with the case after it, and recorded to the encrypted per-case registry as recall insurance.",
            .devicesEmptyNote: "No device rows yet. Add one when the device is opened — manufacturer, catalog, size, lot, serial, side, and site are the fields a recall notice asks for.",
            .devicesFrozenNote: "Device rows freeze with the signature — after signing they are immutable, exactly like the signed note.",
            .devicesAddButton: "Add Device",
            .devicesManufacturerField: "Manufacturer",
            .devicesCatalogField: "Catalog number",
            .devicesSizeProfileField: "Size or profile",
            .devicesLotField: "Lot",
            .devicesSerialField: "Serial number",
            .devicesSideField: "Side",
            .devicesSideNone: "None",
            .devicesSiteField: "Site",
            .devicesRereadHeading: "Discrepancy re-reader",
            .devicesRereadButton: "Re-read for discrepancies",
            .devicesRereadHelp: "Compare the dictation, the note's device fields, and the registry rows — mismatches surface as sentences; nothing is ever auto-corrected",
            .devicesRereadNote: "Deterministic rules, run entirely on this Mac: every mismatch names both values and both sources. The re-reader surfaces; the surgeon decides.",
            .adminRecallHeading: "Recall query",
            .adminRecallIntro: "One field over every case's device registry — any part of a manufacturer, catalog number, lot, or serial number. Show-only; the one audit entry it writes carries the result count and nothing else.",
            .adminRecallField: "Manufacturer, catalog, lot, or serial — any part",
            .adminRecallButton: "Search registries",
            .adminRecallHelp: "Search every case's device registry and list the matching cases and devices",
            .adminRecallEmpty: "No matching devices in any case's registry.",
            .adminRecallResultsFormat: "%1$ld matching device(s) across the registries",
            .menuDeviceReread: "Re-read Devices for Discrepancies…",
        ]
    }

    static var spanish: [AppChromeKey: String] {
        [
            .sidebarWorkspaceLabel: "Espacio de trabajo",
            .stepDictate: "Dictar",
            .stepReview: "Revisar",
            .stepOutput: "Exportar",
            .indicatorCurrent: "actual",
            .indicatorDone: "hecho",
            .indicatorNotStarted: "sin empezar",
            .navBack: "Atrás",
            .navKnowledge: "Conocimientos…",
            .forwardParse: "Interpretar → Revisar",
            .forwardGenerate: "Generar la nota",
            .forwardDone: "Terminado",
            .blockedPrefix: "Nota bloqueada.",
            .dictateTitle: "Dictado",
            .dictateStart: "Dictar…",
            .dictateStop: "Detener el dictado",
            .dictateMatchEmpty: "Comience a dictar, o cargue la muestra sintética.",
            .dictateMatchFound: "Coincidencia en la biblioteca",
            .dictateMatchNone: "Aún sin coincidencia en la biblioteca — nombre un procedimiento (por ejemplo \"aumento de mama\"), o elija uno en la pantalla de revisión.",
            .dictateNoTranscriptYet: "Aún sin transcripción. Si no aparece nada mientras habla, este Mac no tiene el modelo de voz local — active Dictado una vez en Ajustes ▸ Teclado ▸ Dictado y pulse Dictar de nuevo.",
            .dictateOpenDictationSettings: "Abrir ajustes de Dictado…",
            .clinicalEntitiesHeading: "Entidades clínicas (detectadas por modelo, para revisión)",
            .clinicalEntitiesNone: "Ninguna detectada — o la batería de modelos no está verificada en esta máquina; los campos de la nota siguen siendo su verdad.",
            .wizardTitle: "Bienvenido a Kestrel Surgical",
            .wizardSubtitle: "Cuatro pasos rápidos — y el espacio de trabajo es suyo.",
            .wizardLanguagePrompt: "Elija el idioma de la aplicación (los documentos del paciente se eligen después).",
            .wizardIdentityPrompt: "Su nombre, para firmar notas y registros:",
            .wizardIdentityPlaceholder: "Dr. …",
            .wizardIdentityNote: "Registrado solo en esta máquina. La plantilla del consultorio (Ajustes ▸ Consultorio) guarda el equipo completo.",
            .wizardDictationPrompt: "Comprobación de dictado: ¿puede este Mac transcribir en el dispositivo?",
            .wizardDictationProbe: "Comprobar dictado",
            .wizardDictationNote: "Si no está listo: active Dictado una vez en Ajustes del Sistema (el botón inferior lo abre) y vuelva a comprobar.",
            .wizardDictationNotReady: "No listo — active Dictado de Apple una vez y vuelva a comprobar.",
            .wizardEnginePrompt: "Comprobación de asistencia IA (opcional): ¿responde un motor local en el punto fijo?",
            .wizardEngineProbe: "Probar conexión",
            .wizardEngineReachable: "Motor accesible — la asistencia de modelo está disponible.",
            .wizardEngineNote: "La aplicación funciona completamente sin motor; las funciones de asistencia simplemente quedan apagadas. Punto: http://127.0.0.1:8080/v1",
            .wizardBack: "Atrás",
            .wizardSkip: "Saltar al final",
            .wizardNext: "Continuar",
            .wizardDone: "Listo",
            .helpManualButton: "Abrir el Manual del Operador",
            .helpKnownIssuesButton: "Problemas conocidos",
            .healthHeading: "Salud del sistema",
            .healthReprobe: "Volver a comprobar",
            .healthEmpty: "Comprobando…",
            .laDoseTitle: "Comprobación de dosis de anestésico local",
            .laDoseDone: "Listo",
            .laDoseInputs: "Entradas",
            .laDoseAgent: "Agente",
            .laDoseWeight: "Peso del paciente (kg)",
            .laDoseConcentration: "Concentración",
            .laDoseVolume: "Volumen previsto (mL)",
            .laDoseVerdict: "Veredicto (techo publicado, calculado en vivo)",
            .laDoseRecord: "Registrar esta comprobación",
            .laDoseRecorded: "Registrado — el veredicto está en la pista de auditoría (sin datos: agente, veredicto, mg, techo).",
            .safetyTitle: "Compuertas de seguridad (PS-1)",
            .safetyVTETogglePrefix: "Factor de TEV:",
            .safetyNicotineStatus: "Estado de nicotina",
            .safetyDoseTool: "Comprobación de dosis…",
            .safetyNicotineNone: "ninguno",
            .safetyNicotineCurrent: "uso actual",
            .safetyNicotineCessation: "cesación < 4 semanas",
            .dictateListening: "Escuchando — el reconocimiento se ejecuta en esta Mac.",
            .dictatePause: "Pausar",
            .dictateResume: "Reanudar",
            .dictatePausedStatus: "En pausa — el micrófono está silenciado; Reanudar continúa el mismo dictado.",
            .dictateVoiceCommandHint: "Comandos de voz: «nuevo párrafo», «punto», «coma», «detener dictado» — puntúan y controlan, nunca se transcriben como texto.",
            .dictateEditorHint: "Escriba, pegue o dicte en esta Mac. El reconocimiento y la extracción son deterministas — el mismo texto siempre se interpreta igual. El dictado corre por completo en el equipo; nada se envía a ningún servidor.",
            .dictateParseButton: "Interpretar → Revisar",
            .loadDemoMenu: "Cargar demo…",
            .classicSample: "Muestra clásica extensa (Dr. Synth)",
            .reviewNothingParsed: "Nada interpretado — vuelva atrás y dicte primero.",
            .fieldPreop: "Diagnóstico preoperatorio",
            .fieldPostop: "Diagnóstico postoperatorio",
            .fieldEBL: "Pérdida de sangre (mL)",
            .fieldTourniquet: "Torniquete (minutos)",
            .fieldComplications: "Complicaciones",
            .fieldDressing: "Vendaje",
            .fieldDisposition: "Destino",
            .fieldProcedure: "Procedimiento",
            .fieldChoose: "Elegir…",
            .fieldLaterality: "Lateralidad",
            .sideLeft: "Izquierda",
            .sideRight: "Derecha",
            .sideBilateral: "Bilateral",
            .lateralityRequiredNote: "Obligatorio para este procedimiento — la nota se niega a generarse sin un lado confirmado.",
            .lateralityOptionalNote: "Opcional — sin fijar se muestra como \"No documentado\".",
            .lateralityNoneNote: "No aplica a este procedimiento; un lado dictado se descarta.",
            .lateralityNoProcedureNote: "Elija primero un procedimiento — la lateralidad se valida contra la biblioteca.",
            .procedurePickerHint: "Elija el procedimiento entre los \(ProcedureLibrary.all.count) de la biblioteca",
            .reviewCPTHeading: "Sugerencias de CPT",
            .reviewNoSuggestions: "Aún no hay sugerencias de códigos.",
            .reviewApprove: "Aprobar",
            .reviewApproveHelp: "Aprobar",
            .reviewNotePreview: "Vista previa de la nota (en vivo)",
            .outputNoteHeading: "Nota operatoria",
            .outputNoteRefused: "La nota se negó a generarse — vuelva a Revisar.",
            .outputCodesHeading: "Códigos CPT aprobados",
            .outputNoCodes: "Ninguno aprobado — los códigos son consultivos y se adjuntan solo al aprobarlos.",
            .outputTeachingHeading: "Copia docente",
            .outputRiskGreen: "A · riesgo bajo",
            .outputRiskYellow: "B · reemplazado",
            .outputRiskOrange: "C · requiere revisión",
            .outputRiskRed: "D · exportación supervisada",
            .outputCopyNote: "Copiar la nota",
            .outputCopyTeaching: "Copiar la copia docente",
            .outputPatientSheet: "Hoja del paciente",
            .outputExportText: "Exportar .txt",
            .outputExportPDF: "Exportar PDF…",
            .casesTitle: "Casos",
            .casesSubtitle: "Cifrados en esta Mac. Borrador → Firmado → Archivado — el cirujano lo firma todo.",
            .casesBound: "El escriba está vinculado al borrador de este caso",
            .casesNewCase: "Caso nuevo…",
            .casesSearchPlaceholder: "Buscar casos…",
            .casesEmpty: "Aún no hay casos.",
            .casesNoMatch: "Ningún caso coincide con esta búsqueda.",
            .casesCreateFirst: "Crear el primer caso…",
            .statusDraft: "Borrador",
            .statusSigned: "Firmado",
            .statusArchived: "Archivado",
            .actionOpenInScribe: "Abrir en el escriba",
            .actionSign: "Firmar…",
            .actionView: "Ver",
            .actionArchive: "Archivar",
            .actionHistory: "Historial…",
            .recoveryHeading: "Almacén de casos recuperado",
            .recoveryDismiss: "Descartar",
            .recoveryReplayedNote: "Se recuperaron {n} entradas del registro tras el último fallo.",
            .recoveryTornNote: "Se descartó un guardado interrumpido a mitad de escritura (la ventana del fallo); todo lo anterior fue recuperado.",
            .recoveryDamagedNote: "Se omitieron {n} entradas dañadas del registro — permanecen en disco, intactas.",
            .recoveryManifestRebuiltNote: "El índice de casos fue reconstruido a partir de los archivos cifrados.",
            .recoveryHealedNote: "Se corrigieron {n} estados de casos según la verdad de los registros.",
            .recoveryDroppedNote: "{n} filas del índice nombraban archivos inexistentes y fueron descartadas; nada más se tocó.",
            .recoveryQuarantinedPrefix: "En cuarentena (conservado, no borrado)",
            .storeUnavailableTitle: "El almacén de casos no está disponible",
            .storeUnavailableBody: "La clave de cifrado del almacén no pudo leerse del Llavero de esta Mac, así que ningún dato de casos puede protegerse. No se escribió nada.\n\nSalga y vuelva a abrir, o contacte a su operador — el almacén no funciona sin protección.",
            .newCaseTitle: "Caso nuevo",
            .newCaseTitlePlaceholder: "Título del caso (p. ej. \"Aumento — quirófano 2\")",
            .newCaseStartFrom: "Comenzar desde",
            .newCaseTemplatePreview: "Vista previa de la plantilla:",
            .newCaseCaption: "El caso se crea como borrador, cifrado en esta Mac, y el escriba se abre vinculado a él.",
            .newCaseCreate: "Crear y abrir el escriba",
            .cancel: "Cancelar",
            .signTitle: "Firmar el caso",
            .signBody: "quedará congelado: la nota la construye el núcleo determinista, su nombre y el hash del contenido quedan registrados, y el caso ya no podrá editarse.",
            .signSurgeonField: "Cirujano que firma (obligatorio)",
            .signCaption: "Si la nota se niega a generarse a partir del dictado de este caso, la firma se rechaza con el motivo — el almacén nunca firma lo que el núcleo no respalda.",
            .signButton: "Firmar y congelar",
            .historyTitle: "Historial de versiones",
            .historyCaption: "cada cambio es una versión; restaurar añade, nunca destruye.",
            .historySelectHint: "Seleccione una versión para previsualizar su dictado.",
            .historyRestore: "Restaurar esta versión",
            .historyRestoreFrozenHelp: "Los casos firmados y archivados están congelados — restaurar solo aplica a borradores",
            .historyVersionsSuffix: "versiones · restaurar añade una versión nueva",
            .historyCharacters: "caracteres",
            .whyCreated: "Caso creado",
            .whyAutosave: "Guardado automático",
            .whyManual: "Guardado manual",
            .whyRestore: "Restauración",
            .whySign: "Firmado",
            .detailDictation: "Dictado",
            .detailSignedNote: "Nota firmada",
            .detailSignature: "Firma",
            .detailSignedBy: "Firmado por",
            .detailContentHash: "SHA-256 del contenido",
            .close: "Cerrar",
            .knowledgeTitle: "Base de conocimientos",
            .knowledgeSubtitle: "Respuestas de educación al paciente citadas textualmente de los documentos incluidos. Cuando el corpus no puede sustentar una respuesta, Kestrel lo dice en lugar de adivinar.",
            .knowledgeAskPlaceholder: "Pregunte sobre recuperación, actividad, cuidados de la herida o señales de alarma…",
            .knowledgeAsk: "Preguntar",
            .knowledgeCitations: "Citas — textuales",
            .knowledgeAbstained: "Sin respuesta citada — Kestrel se abstiene",
            .knowledgeAbstainCaption: "La abstención es la respuesta diseñada para preguntas que el corpus incluido no puede sustentar con citas.",
            .knowledgeTryThese: "Pruebe una de estas",
            .knowledgeSelectHint: "Haga una pregunta arriba — las respuestas citan el corpus de educación al paciente palabra por palabra, con citas.",
            .knowledgeFooter: "Determinista y sin conexión: la misma pregunta da la misma respuesta siempre. Solo contenido educativo — nunca reemplaza la guía de su equipo quirúrgico.",
            .commsLanguage: "Idioma",
            .commsCopy: "Copiar",
            .commsExport: "Exportar .txt",
            .commsDone: "Listo",
            .commsExportFailed: "Falló la exportación",
            .helpTitle: "Ayuda de Kestrel Surgical",
            .helpSubtitle: "Respuestas en lenguaje claro, sin conexión. Todo lo que aquí se describe es comportamiento determinista, en esta Mac.",
            .helpLanguage: "Idioma de la ayuda",
            .settingsInference: "Inferencia",
            .settingsEndpointCaption: "Servidor local solo para verificaciones",
            .settingsLoopbackGood: "Solo local — nada sale de esta Mac",
            .settingsLoopbackBad: "No es una dirección de bucle local — postura solo local",
            .settingsEndpointField: "Servidor",
            .settingsSave: "Guardar",
            .settingsSaveHelp: "Validar y almacenar el servidor",
            .settingsTesting: "Probando…",
            .settingsTestButton: "Probar conexión",
            .settingsSaved: "Guardado.",
            .settingsNoContact: "No se contacta ningún servidor hasta que usted pruebe.",
            .settingsContacting: "Contactando el servidor…",
            .settingsReset: "Restablecer el predeterminado",
            .settingsResetHelp: "Volver al servidor de bucle local predeterminado",
            .settingsBodyOne: "Este servidor se usa solo para verificaciones contra un servidor compatible con OpenAI que usted ejecute localmente (ADR-003 §4: a nivel de protocolo, nunca una dependencia de compilación). Las notas operatorias, las sugerencias de CPT y las respuestas de la base de conocimientos las produce por completo el núcleo determinista en esta Mac — ninguna llama a un modelo y ninguna cambia cuando este servidor no responde.",
            .settingsBodyTwo: "No hay opciones de nube, y el campo lo exige: solo direcciones de bucle local en esta Mac (localhost, 127.x.x.x, ::1) pueden guardarse — cualquier otra se rechaza. Los servidores locales no necesitan clave de API — ninguna se almacena.",
            .settingsReachableModels: "Disponible — el servidor lista modelo(s) en",
            .settingsReachable: "Disponible en",
            .settingsConsentTitle: "Consentimiento para llamadas al modelo",
            .settingsConsentCaption: "Ninguna solicitud sale de esta Mac sin un consentimiento registrado. Retírelo cuando quiera; toda llamada al modelo se detiene.",
            .settingsConsentGranted: "Concedido — las llamadas al modelo pueden proceder.",
            .settingsConsentAbsent: "No concedido — no se realizará ninguna llamada al modelo.",
            .settingsConsentGrant: "Conceder consentimiento",
            .settingsConsentGrantHelp: "Registrar el consentimiento para llamadas al servidor local",
            .settingsConsentWithdraw: "Retirar",
            .settingsConsentWithdrawHelp: "Retirar el consentimiento — toda llamada futura al modelo queda bloqueada",
            .settingsModelsTab: "Modelos",
            .settingsInferenceTab: "Inferencia",
            .modelsIntro: "Artefactos de modelos locales, gestionados con su consentimiento: nada se descarga hasta que pulse Descargar, cada descarga se verifica contra un SHA-256 fijado antes de instalar nada, y un artefacto corrupto se rechaza — nunca se «repara». Son artefactos para un servidor local compatible con OpenAI o para el módulo NER de esta app; ningún modelo se ejecuta dentro de Kestrel Surgical, y nada aquí envía datos de pacientes a ninguna parte.",
            .modelsDownloadButton: "Descargar",
            .modelsStateAbsent: "Sin descargar",
            .modelsStateDownloading: "Descargando…",
            .modelsStateVerifying: "Verificando…",
            .modelsStateVerifiedReady: "Verificado — listo",
            .modelsStateCorruptRefusedPrefix: "Rechazado:",
            .modelsPathNote: "Los artefactos se instalan en %@ — coloque ahí archivos verificados manualmente si lo prefiere; se juzgan únicamente por sus resúmenes.",
            .modelsBadgeHeading: "Estado de la puerta de evaluación",
            .modelsSpecFormat: "%1$@ · %2$@ M parámetros · %3$@ en disco · %4$@ de contexto · licencia %5$@",
            .modelsSpecFormatNoContext: "%1$@ · %2$@ M parámetros · %3$@ en disco · licencia %4$@",
            .settingsProceduresTab: "Procedimientos",
            .procMgrIntro: "Los procedimientos propios de esta consulta, cifrados con la disciplina del almacén de casos: los cincuenta integrados permanecen inmutables; todo lo que ve aquí procede de la práctica y lleva versiones — las ediciones se añaden, nada se destruye — y un procedimiento de práctica fluye por análisis, nota y codificación exactamente igual que uno integrado.",
            .procMgrBuiltInNote: "Los integrados no se editan aquí: la biblioteca de cincuenta procedimientos son datos del producto fijados por verificación.",
            .procMgrEmpty: "Aún no hay procedimientos de práctica. Añada uno y fluirá por análisis, nota y codificación como uno integrado.",
            .procMgrAddButton: "Añadir procedimiento",
            .procMgrImportButton: "Importar JSON…",
            .procMgrExportButton: "Exportar JSON…",
            .procMgrEditButton: "Editar",
            .procMgrDeprecateButton: "Deprecar",
            .procMgrDeprecatedBadge: "Deprecado — oculto para los casos nuevos; los casos existentes quedan intactos.",
            .procMgrHistoryHeading: "Historial de versiones",
            .procMgrVersionFormat: "v%1$ld — %2$@ — %3$@",
            .procMgrVersionDeprecatedSuffix: "(deprecado en esta versión)",
            .procMgrSpecCPTFormat: "CPT %@",
            .procMgrSpecCPTRefused: "Sin CPT único — la codificación se niega antes que adivinar.",
            .procMgrStoreRefusedHeading: "Almacén de procedimientos rechazado",
            .procMgrRefusalPrefix: "Rechazado:",
            .procMgrNameField: "Nombre",
            .procMgrSynonymsField: "Sinónimos",
            .procMgrSynonymsHint: "Separados por comas; el analizador reconoce cada uno igual que el sinónimo de un integrado.",
            .procMgrRegionField: "Región anatómica",
            .procMgrLateralityField: "Lateralidad",
            .procMgrLateralityNone: "Sin lateralidad",
            .procMgrLateralityOptional: "Lateralidad opcional",
            .procMgrLateralityRequired: "Lateralidad obligatoria",
            .procMgrImplantToggle: "Requiere campos de implante",
            .procMgrTourniquetToggle: "Requiere campo de torniquete",
            .procMgrCPTField: "Código CPT",
            .procMgrCPTHint: "Déjelo vacío cuando ningún código único es honesto — la codificación se niega antes que adivinar.",
            .procMgrSaveButton: "Guardar",
            .procMgrCancelButton: "Cancelar",
            .settingsPracticeTab: "Consulta",
            .practiceIntro: "La identidad operativa de esta consulta — el perfil y la lista de cirujanos — cifrada con la disciplina del almacén de casos.",
            .practiceProfileHeading: "Perfil de la consulta",
            .practiceProfileNameField: "Nombre de la consulta",
            .practiceProfileContactField: "Contacto",
            .practiceProfileSaveButton: "Guardar perfil",
            .practiceRosterHeading: "Lista de cirujanos",
            .practiceRosterNote: "El nombre de cada cirujano de la lista se elimina de la copia docente mediante el desidentificador — la lista amplía la cobertura de desidentificación, nunca la reduce.",
            .practiceRosterEmpty: "Aún no hay cirujanos en la lista. Añada uno y su nombre se eliminará de la copia docente desde ese momento.",
            .practiceRosterNameField: "Nombre del cirujano",
            .practiceRosterRoleField: "Rol",
            .practiceRoleAdmin: "Administrador",
            .practiceRoleSurgeon: "Cirujano",
            .practiceRosterAddButton: "Añadir cirujano",
            .practiceRosterRemoveButton: "Quitar",
            .practiceStoreRefusedHeading: "Almacén de la consulta rechazado",
            .practiceRefusalPrefix: "Rechazado:",
            .settingsDataTab: "Datos",
            .dataIntro: "El ciclo de vida de los datos del almacén de casos: copias selladas, restauración total o nada, borrado seguro y retención — cada acción destructiva la inicia usted, y todas quedan escritas en la auditoría.",
            .dataBackupSection: "Copia de seguridad",
            .dataBackupButton: "Hacer copia del almacén ahora",
            .dataBackupLastFormat: "Última copia: %@",
            .dataBackupNoneYet: "Aún no hay copias.",
            .dataBackupCountFormat: "%1$ld archivos · %2$ld bytes",
            .dataRestoreSection: "Restaurar",
            .dataRestorePickLabel: "Copias selladas, la más reciente primero",
            .dataRestoreButton: "Restaurar…",
            .dataRestoreConfirmTitle: "¿Restaurar esta copia?",
            .dataRestoreConfirmMessage: "Restaurar reemplaza TODO el almacén de casos con el contenido de la copia — nunca combina. Se conserva una copia de seguridad del estado actual junto a las copias. Una copia corrupta o incompleta se rechaza y no cambia nada.",
            .dataRestoreConfirmButton: "Restaurar todo o nada",
            .dataRetentionSection: "Retención",
            .dataRetentionOffNote: "La retención está DESACTIVADA de forma predeterminada. Nada se archiva y nada se elimina hasta que usted la active aquí explícitamente.",
            .dataRetentionEnableToggle: "Activar retención",
            .dataRetentionAutoArchiveFormat: "Autoarchivar casos firmados tras %ld días",
            .dataRetentionPurgeFormat: "Purgar casos archivados tras %ld días",
            .dataRetentionDaysUnit: "días",
            .dataRetentionFactsNote: "El vencimiento se calcula solo a partir de los hechos del manifiesto del almacén (estado y última actualización). Un caso purgado se borra de forma segura, y cada ejecución de retención se audita.",
            .dataRetentionSaveButton: "Guardar política de retención",
            .dataRetentionSavedNote: "Política de retención guardada.",
            .dataWipeSection: "Borrado seguro",
            .dataWipeCasePickerLabel: "Caso a eliminar",
            .dataWipeCaseButton: "Eliminar caso…",
            .dataWipeCaseConfirmTitle: "¿Borrar de forma segura este caso?",
            .dataWipeCaseConfirmMessage: "El caso y su historial de versiones se sobrescriben en el sitio y luego se eliminan. Esto no se puede deshacer.",
            .dataWipeStoreButton: "Borrar de forma segura TODO el almacén de casos…",
            .dataWipeStoreConfirmTitle: "¿Borrar TODO el almacén de casos?",
            .dataWipeStoreConfirmMessage: "Cada caso, historial y plantilla se sobrescribe en el sitio y luego se elimina — haga antes una copia si algo debe sobrevivir. Esto no se puede deshacer.",
            .dataWipeHonestyNote: "Honestidad del borrado: los archivos se sobrescriben con tres pasadas sincronizadas antes de eliminarse. En almacenamiento SSD, el nivelado de desgaste impide que cualquier software garantice que cada celda física se reescriba — el cifrado de volumen FileVault es el control real en reposo, y este producto lo dice claramente en vez de prometer más.",
            .dataNoticePrefix: "Ciclo de vida de datos:",
            .menuBackUpCaseStore: "Hacer copia del almacén de casos",
            .settingsLicenseTab: "Licencia",
            .licenseIntro: "La licencia de este Mac: importe el archivo de licencia de dos líneas emitido para su consulta y el derecho que otorga se muestra abajo, con honestidad. Una licencia ausente, inválida o caducada nunca bloquea el trabajo clínico — la app funciona en modo equivalente a prueba.",
            .licenseEntitlementHeading: "Derecho de uso",
            .licenseImportButton: "Elegir archivo de licencia…",
            .licenseImportHint: "Un archivo de licencia son dos líneas: los datos JSON y la firma — emitido por Northlatch Labs con la clave de firma de producción o con la piloto.",
            .licenseLocalOnlyNote: "La validación es sin conexión y solo local: el archivo permanece en este Mac, no se contacta con ningún servidor y no se usa red alguna en el licenciamiento.",
            .licenseSeatsHonestyNote: "Los puestos están licenciados con honestidad, no se aplican: este producto aún no tiene infraestructura multiusuario, así que el número se muestra exactamente como fue firmado y no se afirma nada más.",
            .dataBackupsLocationFormat: "Las copias se sellan, verifican y listan desde %@",
            .dataRetentionRanFormat: "Retención ejecutada: %1$ld caso(s) autoarchivado(s), %2$ld caso(s) purgado(s).",
            .menuDataSection: "Datos",
            .menuRestoreBackup: "Restaurar copia…",
            .menuWipeStore: "Borrar de forma segura el almacén de casos…",
            .eulaSheetTitle: "Acuerdo de licencia de usuario final",
            .eulaSheetPreamble: "Kestrel Surgical se usa conforme al EULA resumido abajo, reproducido fielmente de la plantilla entregada. La aceptación queda registrada en este Mac antes del primer uso clínico — con nombre, versión y hora — y el texto completo se entrega con la documentación.",
            .eulaAcceptButton: "Aceptar",
            .eulaDeclineButton: "Rechazar",
            .eulaDeclinedSentence: "El uso clínico requiere la aceptación de estos términos. Puede aceptar ahora o salir de la app — no se asume nada.",
            .eulaTemplateVersionFormat: "Versión de la plantilla %1$@ — %2$@",
            .eulaRecordFailedSentence: "La aceptación no pudo registrarse en este Mac — no se asumió nada. Intente aceptar de nuevo, o salga.",
            .phiguardTitle: "Guardián de PHI",
            .phiguardIntro: "El espacio de depurado: su dictado a la izquierda, el texto desidentificado a la derecha, un candidato a la vez. Aceptar conserva el reemplazo del núcleo, rechazar restaura el original, y un valor sustituto puede reescribirse. Cada decisión queda registrada y el artefacto se sella de forma determinista — nada cambia en silencio.",
            .phiguardEmpty: "Todavía no hay dictado que recorrer. Dicte o abra un caso primero — el Guardián recorre el documento del que se construye la copia docente.",
            .phiguardBeforeHeading: "ANTES — el dictado",
            .phiguardAfterHeading: "DESPUÉS — recorrido",
            .phiguardWalkHeading: "El recorrido",
            .phiguardCandidateCounterFormat: "Candidato %1$d de %2$d",
            .phiguardPrevious: "Anterior",
            .phiguardNext: "Siguiente",
            .phiguardNoCandidates: "El núcleo no encontró nada que depurar en este documento — no hay candidato que recorrer.",
            .phiguardOriginalLabel: "Original:",
            .phiguardRenderedLabel: "Renderizado:",
            .phiguardKindLabel: "Clase:",
            .phiguardAcceptButton: "Aceptar",
            .phiguardRejectButton: "Rechazar — restaurar el original",
            .phiguardAcceptedTag: "aceptado",
            .phiguardRejectedTag: "rechazado — original restaurado",
            .phiguardEditedTag: "sustituto editado",
            .phiguardSurrogateFieldLabel: "Valor sustituto",
            .phiguardSurrogateApplyButton: "Aplicar sustituto",
            .phiguardSurrogateNote: "Este candidato renderiza un valor sustituto — una ficción determinista del núcleo. Puede reescribirlo; manténgalo ficticio (rangos reservados, un nombre inventado), nunca PHI real. La edición aplicada vuelve a sellar el artefacto de forma determinista.",
            .phiguardPinnedNote: "El renderizado de este candidato está fijado por las reglas del núcleo (una etiqueta, una fecha desplazada, un código postal truncado) — la coherencia de todo el documento es el contrato, así que aquí no es editable.",
            .phiguardEditRefusedSentence: "La edición fue rechazada: el campo está vacío, o el renderizado de este candidato está fijado por las reglas del núcleo. No se registró nada y nada cambió.",
            .phiguardDecisionsHeading: "Registro de decisiones — cada decisión registrada",
            .phiguardNoDecisions: "Aún sin decisiones — el DESPUÉS es el depurado propio del núcleo, sin tocar.",
            .phiguardDecisionKept: "aceptado",
            .phiguardDecisionRestored: "rechazado — original restaurado",
            .phiguardDecisionEdited: "sustituto editado",
            .phiguardSealFormat: "Sello (determinista — reproducirlo lo re-genera): %@",
            .phiguardReportHeading: "Informe del núcleo",
            .phiguardOpenWorkspace: "Abrir en Guardián de PHI…",
            .phiguardOpenHelp: "Abrir el espacio de depurado: recorra este dictado candidato por candidato antes de que salga de la máquina.",
            .dialogDiscardForCaseTitle: "¿Abrir este caso y descartar el dictado sin guardar?",
            .dialogOpenCaseConfirm: "Descartar el dictado y abrir el caso",
            .dialogDiscardTitle: "¿Descartar esta nota y empezar otra?",
            .dialogDiscardBody: "El dictado, la interpretación y las aprobaciones de códigos en pantalla existen solo en esta ventana — no se ha guardado nada. Borrarlos no puede deshacerse.",
            .dialogDiscardConfirm: "Descartar la nota y empezar otra",
            .dialogWorkspaceNotRestored: "Estado del espacio de trabajo no restaurado",
            .dialogAuditTitle: "El registro de auditoría requiere atención",
            .dialogAuditRepair: "Reparar la escritura interrumpida",
            .dialogCaseStoreRefused: "El almacén de casos se negó",
            .dialogExportFailed: "Falló la exportación",
            .dialogReleaseTitle: "¿Publicar la copia docente?",
            .dialogReleaseConfirm: "Reconocer y continuar",
            .menuNewNote: "Nota nueva",
            .menuNewCase: "Caso nuevo…",
            .menuSaveDraft: "Guardar borrador",
            .menuLoadDemo: "Cargar demo",
            .menuExportSection: "Exportar",
            .menuExportText: "Exportar la nota como texto…",
            .menuExportPDF: "Exportar PDF…",
            .menuPatientSheet: "Hoja del paciente…",
            .menuCopyNote: "Copiar la nota",
            .menuNoteMenu: "Nota",
            .menuBack: "Atrás",
            .menuLanguage: "Idioma",
            .menuEnglish: "English",
            .menuSpanish: "Español",
            .languageEnglish: "English",
            .languageSpanish: "Español",
            // NER link (mission 2.6)
            .nerSuggestHeading: "Sugerencias de desidentificación",
            .nerRulesFloorNote: "Los hallazgos de las reglas siempre se aplican. Un candidato del modelo entra en la copia docente solo cuando usted lo acepta.",
            .nerFlaggedByRules: "Reglas",
            .nerFlaggedByModel: "Modelo",
            .nerAccept: "Aceptar",
            .nerAcceptHelp: "Incluir este candidato del modelo en la depuración de la copia docente",
            .nerModelNothingNew: "El modelo no encontró nada que las reglas hayan pasado por alto.",
            .nerModelSectionTitle: "Modelo neuronal de NER",
            .nerModelVerifiedLine: "Instalado — huella verificada (SHA-256).",
            .nerModelAbsentLine: "No instalado — la protección con solo reglas está plenamente activa.",
            .nerModelMismatchLine: "Instalado, pero la huella no coincide con el hash fijado — el modelo no se cargará. La protección con solo reglas está plenamente activa.",
            .nerModelLoadFailedLine: "Instalado y verificado, pero el entorno de ejecución se negó a cargarlo — la protección con solo reglas está plenamente activa.",
            .nerModelPathCaption: "El operador instala este modelo a mano según el MANUAL DEL OPERADOR §7. La aplicación nunca lo descarga.",
            .nerModelPathLabel: "Ruta del artefacto",
            // Augmentation passes (mission 2.3)
            .augSuggestHeading: "Sugerencias de IA (en cuarentena)",
            .augQuarantineNote: "Nada entra en la nota hasta que usted lo acepte. Las sugerencias no aceptadas o rechazadas nunca tocan la nota.",
            .augBoundaryBlockedTitle: "Salida bloqueada — resuelve primero las sugerencias de IA",
            .augGetSuggestions: "Obtener sugerencias de IA",
            .augGetSuggestionsHelp: "Pedir al servidor local sugerencias de campos en cuarentena",
            .augRunning: "Consultando el servidor local…",
            .augNoticesHeading: "Estado del modelo",
            .augShowRawAnswer: "Mostrar la respuesta sin procesar del modelo",
            .augValidationTitle: "Validación de respuestas de IA",
            .augStrictnessLabel: "Validación",
            .augStrictnessStrict: "Estricta (original)",
            .augStrictnessLoose: "Flexible (conserva las líneas buenas)",
            .augBudgetLabel: "Tiempo de espera",
            .augValidationCaption: "Estricta: una entrada defectuosa descarta toda la respuesta — el valor original. Flexible: las entradas inutilizables se omiten y las buenas quedan para su aceptación o rechazo. El tiempo de espera es cuántos segundos espera la app al modelo antes de rendirse (45 s de fábrica; súbelo para modelos grandes en CPU).",
            .augPassFieldExtraction: "Extracción de campos",
            .augPassDiscrepancyCheck: "Verificación del dictado",
            .augPassMissingFieldPrompt: "Campos faltantes",
            .augPassProsePolish: "Pulido de redacción",
            .augCurrentLabel: "Actual",
            .augProposedLabel: "Propuesto",
            .augAccept: "Aceptar",
            .augAcceptHelp: "Aceptar esta sugerencia en la nota a través del registro de cambios",
            .augModelAssistedTag: "Asistido por modelo",
            .knowledgeManageCorpus: "Gestionar corpus…",
            .corpusManagerTitle: "Gestor de corpus",
            .corpusManagerIntro: "Importe un archivo PDF o Markdown local y se convertirá en un documento citable de la base de conocimiento. Todo se procesa en este Mac: nunca se descarga nada de la red. Un documento sin declaración de licencia se importa igualmente y se marca como Licencia no verificada: honestidad, nunca un bloqueo.",
            .corpusBundledHeading: "Corpus incluido",
            .corpusBundledLine: "Documentos de educación para pacientes incluidos: %@ — creados por el producto, siempre presentes.",
            .corpusImportedHeading: "Documentos importados",
            .corpusImportedEmpty: "Aún no hay documentos importados. Elija Importar… para añadir un archivo PDF o Markdown local.",
            .corpusImportButton: "Importar…",
            .corpusRemoveButton: "Quitar",
            .corpusRemoveConfirmTitle: "¿Quitar este documento?",
            .corpusRemoveConfirmMessage: "«%@» dejará de ser recuperable. Las citas ya emitidas sobre él se mantienen completas.",
            .corpusLicenseHeading: "Declaración de licencia",
            .corpusLicensePlaceholder: "p. ej., CC BY 4.0, uso interno, dominio público",
            .corpusLicenseSaveButton: "Guardar licencia",
            .corpusUnverifiedBadge: "Licencia no verificada",
            .corpusLicenseBadgeFormat: "Licencia: %@",
            .corpusSourceFormat: "Origen: %@",
            .corpusAddedFormat: "Añadido: %@",
            .corpusSectionsFormat: "Secciones: %@",
            .corpusPastCitationsHeading: "Citas anteriores",
            .corpusPastCitationsEmpty: "Ninguna respuesta ha citado un documento todavía.",
            .corpusPastCitationsNote: "Estas citas se mantienen completas aunque su documento se elimine después.",
            .corpusImportRefusedTitle: "Importación rechazada",
            .corpusStoreRefusedTitle: "Almacén del corpus rechazado",
            // Safety interlocks (mission 3.3)
            .interlockBilateralHeading: "Confirmación bilateral",
            .interlockBilateralNote: "Los códigos de este caso implican cirugía bilateral. Confirme explícitamente el lado aquí, en el paso de codificación — un caso bilateral sin confirmar no puede firmarse.",
            .interlockConfirmSide: "Confirmar lado",
            .interlockConfirmSideHelp: "Registrar la confirmación explícita izquierda/derecha/bilateral en el paso de codificación",
            .interlockConfirmedPrefix: "Confirmado",
            .interlockClearConfirmation: "Quitar",
            .interlockClearHelp: "Eliminar la confirmación de lateralidad registrada",
            .interlockUnconfirmedNote: "Sin confirmar — la firma sigue bloqueada hasta confirmar el lado explícitamente.",
            .interlockChecklistHeading: "Lista de eventos nunca (never events)",
            .interlockChecklistNote: "Revise cada evento nunca antes de firmar. Un evento nunca sin revisar bloquea la firma.",
            .interlockChecklistToggle: "Revisado",
            .interlockChecklistToggleHelp: "Marcar este evento nunca como revisado",
            .interlockSignRefusedHeading: "Firma rechazada",
            // Coding workbench (mission 3.2)
            .workbenchTitle: "Estación de codificación",
            .reviewOpenWorkbench: "Estación de codificación…",
            .workbenchSuggestionsHeading: "Códigos sugeridos por el motor",
            .workbenchModifierNote: "Cada modificador se muestra con la frase que aplicó el motor — el porqué, no solo el código.",
            .workbenchWarningsHeading: "Advertencias",
            .workbenchWarningBilateral: "Bilateral",
            .workbenchWarningBundling: "Agrupación",
            .workbenchSearchPrompt: "Buscar procedimientos y códigos CPT",
            .workbenchFavoritesNote: "Favoritos primero — guardados solo en este Mac, nunca datos de pacientes.",
            .workbenchFavoriteToggle: "Favorito",
            .workbenchFavoriteToggleHelp: "Fijar o quitar este procedimiento al principio de la búsqueda",
            .workbenchNoApprovedCodes: "Aún no hay códigos aprobados; apruebe al menos una sugerencia para exportar.",
            .workbenchApprovedCountFormat: "Códigos aprobados: %d",
            .workbenchExportClaimBundle: "Exportar paquete de reclamación…",
            .workbenchExportClaimBundleHelp: "Exportar los códigos aprobados con su justificación como paquete de reclamación auditado",
            // PS-2 — el registro de dispositivos, el relector de discrepancias, la consulta de retiro
            .devicesHeading: "Dispositivos implantados",
            .devicesIntro: "Cada fila de dispositivo viaja en los campos estructurados de la nota — editable hasta la firma, congelada con el caso después, y registrada en el registro cifrado por caso como seguro de retiro.",
            .devicesEmptyNote: "Aún no hay filas de dispositivos. Añada una al abrir el dispositivo — fabricante, catálogo, tamaño, lote, serie, lado y localización son los datos que pide un aviso de retiro.",
            .devicesFrozenNote: "Las filas de dispositivos se congelan con la firma — tras firmar son inmutables, exactamente como la nota firmada.",
            .devicesAddButton: "Añadir dispositivo",
            .devicesManufacturerField: "Fabricante",
            .devicesCatalogField: "Número de catálogo",
            .devicesSizeProfileField: "Tamaño o perfil",
            .devicesLotField: "Lote",
            .devicesSerialField: "Número de serie",
            .devicesSideField: "Lado",
            .devicesSideNone: "Ninguno",
            .devicesSiteField: "Localización",
            .devicesRereadHeading: "Relector de discrepancias",
            .devicesRereadButton: "Releer discrepancias",
            .devicesRereadHelp: "Comparar el dictado, los campos de dispositivos de la nota y las filas del registro — las discrepancias aparecen como frases; nada se corrige automáticamente",
            .devicesRereadNote: "Reglas deterministas, ejecutadas por completo en este Mac: cada discrepancia nombra ambos valores y ambas fuentes. El relector muestra; el cirujano decide.",
            .adminRecallHeading: "Consulta de retiro",
            .adminRecallIntro: "Un solo campo sobre el registro de dispositivos de cada caso — cualquier parte de un fabricante, número de catálogo, lote o número de serie. Solo lectura; la única entrada de auditoría que escribe lleva el recuento de resultados y nada más.",
            .adminRecallField: "Fabricante, catálogo, lote o serie — cualquier parte",
            .adminRecallButton: "Buscar en los registros",
            .adminRecallHelp: "Buscar en el registro de dispositivos de cada caso y listar los casos y dispositivos que coinciden",
            .adminRecallEmpty: "Ningún dispositivo coincide en el registro de ningún caso.",
            .adminRecallResultsFormat: "%1$ld dispositivo(s) coincidente(s) en los registros",
            .menuDeviceReread: "Releer dispositivos por discrepancias…",
            .workbenchExportRefusedTitle: "Exportación rechazada",
            // Plastic coding (PS-4)
            .plasticHeading: "Codificación de cirugía plástica",
            .plasticNote: "Las formas plásticas se codifican con la frase de regla junto a cada código — el porqué, visible; la ambigüedad se rechaza por nombre en lugar de adivinar.",
            .plasticShapeLabel: "Forma",
            .plasticShapeATT: "Transferencia de tejido adyacente (escala 14000)",
            .plasticShapeMohs: "Reconstrucción de defecto Mohs",
            .plasticSizePrompt: "Tamaño del defecto en cm² (p. ej. 8.0)",
            .plasticSitePrompt: "Sitio del defecto según lo documentado (p. ej. nariz, mejilla, antebrazo, mano)",
            .plasticLateralityUndocumented: "No documentado",
            .plasticSessionLabel: "Sesión",
            .plasticSessionInitial: "Inicial",
            .plasticSessionStaged: "Por etapas (escisión secuencial)",
            .plasticSessionRepeat: "Repetición, misma sesión",
            .plasticMethodLabel: "Método de reparación documentado",
            .plasticMethodLayeredRepair: "Reparación por planos",
            .plasticMethodGraft: "Injerto",
            .plasticMethodFlap: "Colgajo",
            .plasticMethodGraftAndFlap: "Injerto y colgajo (ambos documentados)",
            .plasticRunButton: "Sugerir códigos plásticos",
            .plasticRunHelp: "Ejecutar el motor plástico determinista sobre los hechos documentados; cada rechazo indica exactamente qué resolver",
            // Pre-op packet + post-op guardian (PS-5)
            .packetCommandTitle: "Armar paquete preoperatorio…",
            .packetSheetTitle: "Paquete preoperatorio",
            .packetOrdersHeading: "Órdenes preoperatorias (borrador — editable por la consulta)",
            .packetConsentHeading: "Borrador de consentimiento",
            .packetInstructionsHeading: "Hoja de instrucciones para el paciente",
            .packetLanguageFormat: "Idioma del paciente: %1$@",
            .packetDraftBadge: "BORRADOR — sin firmar",
            .packetSignedFormat: "Firmado por %1$@",
            .packetSignButton: "Firmar paquete",
            .packetExportButton: "Exportar paquete firmado…",
            .packetExportRefusedTitle: "Exportación rechazada — paquete sin firmar",
            .packetAssemblyRefusedTitle: "Armado del paquete rechazado",
            .packetProvenanceFormat: "Procedencia: %1$@",
            .packetSurgeonPicker: "Cirujano que firma",
            .packetNoSurgeonNotice: "No hay cirujano en el roster para firmar — añada cirujanos en Ajustes ▸ Consulta primero. El paquete sigue en borrador.",
            .followUpHeading: "Seguimiento posoperatorio",
            .followUpTouchpointDay1: "Día 1",
            .followUpTouchpointWeek1: "1 semana",
            .followUpTouchpointWeek6: "6 semanas",
            .followUpStateUpcoming: "Próximo",
            .followUpStateDue: "Pendiente hoy",
            .followUpStateOverdue: "Vencido",
            .followUpStateAttested: "Hecho",
            .followUpRecordButton: "Registrar hecho",
            .followUpDrainHeading: "Criterio para retirar el drenaje",
            .followUpEscalationHeading: "Indicaciones de alerta para conversar (registre la conversación — nunca un diagnóstico)",
            .followUpPhotoHeading: "Indicación de diario fotográfico",
            .followUpShowOnlyNote: "Solo visualización: vencido es un estado, nunca una alarma — nada se programa solo; cada contacto se registra cuando el cirujano lo confirma.",
            .followUpNoSchedule: "No hay calendario de seguimiento para el procedimiento de este caso.",
            .followUpDueChip: "Seguimiento pendiente",
            .followUpOverdueChip: "Seguimiento vencido",
            // Admin Console (mission 4.2)
            .settingsAdminTab: "Administración",
            .adminConsoleIntro: "La cadena de auditoría de la consulta, tal como el almacén la demuestra: un visor en vivo de cada entrada, el estado de la cadena, el uso derivado de las etiquetas y los recuentos propios de la cadena, y un paquete de cumplimiento como evidencia. Esta consola muestra — nunca repara ni añade; la única escritura que realiza es la exportación de cumplimiento, que queda registrada en la propia cadena.",
            .adminHealthHeading: "Estado de la cadena",
            .adminHealthVerifiedFormat: "Verificada — %1$ld entradas · cabeza %2$@",
            .adminHealthFresh: "Nueva — aún no hay entradas; la cadena nunca se ha escrito.",
            .adminHealthDamagedFormat: "Dañada — %1$ld hallazgo(s).",
            .adminHealthFirstFindingLabel: "Primer hallazgo",
            .adminHealthShowOnlyNote: "Solo lectura: esta consola nunca repara ni añade entradas a la cadena.",
            .adminStatsHeading: "Uso — solo etiquetas y recuentos",
            .adminStatsTotalFormat: "Entradas de auditoría: %1$ld",
            .adminStatsModelCallsFormat: "Llamadas al modelo: %1$ld",
            .adminStatsExportsByDayHeading: "Exportaciones por día (UTC)",
            .adminStatsEmpty: "Aún no hay entradas — el uso aparecerá aquí cuando la cadena registre eventos.",
            .adminViewerHeading: "Cadena de auditoría",
            .adminViewerEmpty: "La cadena no contiene entradas.",
            .adminViewerNote: "Las marcas de tiempo son UTC; los detalles son las etiquetas y los recuentos propios de la cadena, verbatim.",
            .adminExportButton: "Exportar paquete de cumplimiento…",
            .adminExportHelp: "Escribir la cadena verificada, los datos del manifiesto y el resumen de uso como archivos txt — la exportación queda auditada",
            .adminExportDoneFormat: "Paquete escrito — %1$ld archivos en %2$@. La exportación queda registrada en la cadena de auditoría (exportPerformed).",
            .adminExportRefusedTitle: "Exportación de cumplimiento rechazada",
            .adminExportDoneTitle: "Paquete de cumplimiento escrito",
            .adminRefreshButton: "Actualizar",
            .adminRefreshHelp: "Releer el almacén de auditoría y reverificar la cadena",
            .adminGateRefusedTitle: "Consola de administración bloqueada",
            .photoClassBreast: "Seno",
            .photoClassRhinoplasty: "Rinoplastia",
            .photoClassFace: "Cara",
            .photoClassHand: "Mano",
            .photoAngleFrontal: "Frontal",
            .photoAngleLeftOblique: "Oblicua izquierda",
            .photoAngleRightOblique: "Oblicua derecha",
            .photoAngleLeftLateral: "Lateral izquierda",
            .photoAngleRightLateral: "Lateral derecha",
            .photoAngleLeftProfile: "Perfil izquierdo",
            .photoAngleRightProfile: "Perfil derecho",
            .photoAngleBase: "Base",
            .photoAngleBilateralDorsal: "Dorsal bilateral",
            .photoAngleBilateralPalmar: "Palmar bilateral",
            .photoCaptureTitle: "Captura de fotos estandarizada",
            .photoCaptureIntro: "Las fotos se archivan bajo la custodia cifrada de este caso, como archivos desidentificados (código de ángulo + fecha y hora) que nunca salen del directorio del caso. Los ángulos estandarizados hacen el registro completo y comparable.",
            .photoCaptureCaseLabel: "Caso",
            .photoCaptureProtocolLabel: "Protocolo de fotos",
            .photoCaptureNoCases: "No hay ningún caso abierto. Las fotos se archivan por caso — abra o cree un caso primero; no se capturó nada.",
            .photoCaptureChecklistHeading: "Lista de ángulos",
            .photoCaptureCapturedCountFormat: "%ld capturada(s)",
            .photoCaptureImportButton: "Importar archivos…",
            .photoCaptureImportHelp: "Importar una o más fotos para este ángulo desde archivos locales — quedan bajo la custodia cifrada de fotos del caso",
            .photoCaptureCameraButton: "Capturar con la cámara",
            .photoCaptureCameraHelp: "Tomar la foto de este ángulo con la cámara (captura en el equipo; requiere acceso a la cámara)",
            .photoCaptureCameraRefused: "No se concedió acceso a la cámara. No se capturó nada — importe archivos en su lugar, o conceda el acceso a la cámara en Ajustes del Sistema.",
            .photoCaptureStoreRefusedTitle: "Archivado de fotos rechazado",
            .photoCaptureFiledFormat: "%ld foto(s) archivada(s) bajo la custodia del caso — registradas en la auditoría solo como conteo, nunca como contenido.",
            .photoCaptureDoneButton: "Listo",
            .phiguardWalkDocumentTab: "Documento",
            .phiguardWalkPhotosTab: "Fotos",
            .phiguardPhotosTitle: "Recorrido de desidentificación de fotos",
            .phiguardPhotosIntro: "Los rostros son datos PHI. La detección se ejecuta en esta Mac (Apple Vision, en el equipo); nada se exporta sin el recorrido cuando hay rostros, y una detección fallida le pide verificar manualmente — nunca una aprobación silenciosa.",
            .phiguardPhotosCaseLabel: "Caso",
            .phiguardPhotosEmpty: "Aún no hay fotos archivadas bajo este caso. Archívelas desde la superficie de Casos (Fotos…) o la hoja de captura.",
            .phiguardPhotoFacesFormat: "%ld rostro(s) detectado(s)",
            .phiguardPhotoNoFaceSentence: "No se detectó ningún rostro — verifique manualmente.",
            .phiguardPhotoNoFaceVerifyToggle: "Verificado — no hay rostro",
            .phiguardPhotoStyleLabel: "Estilo de enmascaramiento",
            .phiguardPhotoMaskEyes: "Banda de ojos",
            .phiguardPhotoMaskFull: "Pixelado de rostro completo",
            .phiguardPhotoRestore: "Conservar original (sin máscara)",
            .phiguardPhotoExportButton: "Exportar copia desidentificada…",
            .phiguardPhotoExportHelp: "Exportar esta foto por la puerta del recorrido — enmascarada según su decisión, o el original intacto tras Conservar original",
            .phiguardPhotoExportRefusedTitle: "Exportación de foto rechazada",
            .phiguardPhotoExportDoneFormat: "Copia desidentificada escrita — %ld bytes. La exportación no queda archivada bajo el caso; salió por el panel de guardado que usted aprobó.",
        ]
    }
}
