# Kestrel Surgical — User Guide

*For surgeons. Five minutes, plain words. In-app help (⌘?) carries the same topics in English and Spanish.*

## What this app is

You dictate or type a case. Kestrel turns it into a structured operative note, suggests CPT codes, produces teaching copy, and prints patient instruction sheets in English or Spanish. Everything runs on this Mac. Nothing — audio, text, or identifiers — is ever sent to any server.

Kestrel drafts; you decide. When it is not sure, it refuses and tells you why. It never guesses.

## The three steps

1. **Dictate** — type, paste, or dictate. As you type, the indicator under the field shows whether a library procedure matched (50 procedures).
2. **Review** — everything Kestrel parsed, editable. The note preview on the right updates live. Forward is disabled until the note can build honestly, and the reason is always shown next to the button.
3. **Output** — the finished note, approved codes, and de-identified teaching copy. Copy to the clipboard or export as .txt or PDF.

Advance with **⌘⏎** (or ⌘→), go back with **⌘←**, start a fresh note with **⌘N** (it asks before discarding unsaved work), get help with **⌘?**.

## Dictating

Press **Dictate…** and speak. Recognition runs entirely on this device. If on-device recognition is unavailable (no microphone permission, unsupported machine), Kestrel says so and you type — it never falls back to a server.

The same text always parses the same way. Recognition and extraction are deterministic, so what you review is reproducible.

## Why Kestrel refuses — and what to do

- **"Requires a side"** — the dictation named both sides, or no side, for a procedure where side matters. Set Left, Right, or Bilateral in the laterality picker. A note without a confirmed side is a wrong-site hazard; Kestrel will not template one.
- **"No procedure in the library was recognized"** — name a procedure ("breast aug", "carpal tunnel"), or pick one from the procedure picker on the review screen. Kestrel never maps to the closest-looking procedure.
- **Numbers dictated as words** ("three hundred fifty") are deliberately not trusted as quantities. Say or type the digits, or fill the field in review.
- **Component-coded procedures** (e.g. septorhinoplasty) produce a CPT refusal, not a plausible code. Your coder decides those.

A refusal is not an error. It is Kestrel handing the decision to you.

## CPT suggestions

Suggestions are derived only from documented facts, with modifiers where the documentation supports them (50 bilateral, RT/LT sides, 59 distinct procedures). A suggestion attaches to the note **only when you approve it** with the toggle on the review screen. Advisory — you are the coder of record.

## Teaching copy and risk grades

The teaching copy is your dictation scrubbed of identifiers, with a redaction report. Each copy carries a release-risk grade:

| Grade | Meaning |
|---|---|
| A | Low risk |
| B | Identifiers replaced — review the report |
| C | Review needed before release |
| D | Supervised export only |

Grade C and D mean a human looks before it leaves: when you export or copy a grade C/D teaching copy, Kestrel asks you to **acknowledge the review-candidate count first** — residual terms are acknowledged, never ignored.

## Patient sheets (English / Spanish)

From the Output step, **Patient Sheet** shows pre- and post-operative instructions plus a plain-language consent explainer for the procedure, in either language. Your instructions for the patient always override the sheet.

## The knowledge base (⌘K)

Ask the bundled patient-education corpus a question (recovery, activity, wound care, warning signs). Answers quote the documents **verbatim with citations**. When the corpus cannot support an answer, Kestrel abstains and says why. Dosage questions always abstain.

## Export and the audit trail

**Export .txt** writes one file: the note, approved codes, teaching copy, and the de-identification report. **Export PDF (⌘E)** writes the same document as a paginated PDF with the audit line on every page.

Every artifact that leaves the app is recorded in a tamper-evident audit log on this Mac (a hash chain with an anchored head): .txt and PDF exports, patient-sheet exports, and clipboard copies of the note or teaching copy each write their own entry — counts only, never patient data. If the log is ever damaged or edited, the app tells you and refuses to extend it — it never silently resets. When the damage is an interrupted write (the audit entry landed but its anchor did not — a crash or full disk during an export), the app offers a verified repair that preserves the whole trail.

## Settings (⌘,)

The **Inference** pane holds one setting: the address of a local OpenAI-compatible server, used only by future verification passes. The default is a loopback address. Only loopback addresses on this Mac (localhost, 127.x.x.x, ::1) can be saved — the field refuses everything else, so no cloud or network endpoint can be configured. Nothing in the product depends on it; notes, codes, and answers are produced entirely on this Mac with or without it.

## Privacy, in one line

Dictation, notes, de-identification, coding, and knowledge answers are produced entirely on this machine by deterministic code that never calls a model and never touches a network.

---

*Questions the guide did not answer: ⌘? in the app, or `docs/SECURITY.md` for the architecture detail.*
