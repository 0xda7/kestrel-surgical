# Kestrel Surgical — Unattended Demo Script

*Everything a design partner needs to walk the whole product alone: ~10 minutes, one Mac, no network, no account, no real patient data. The five demo cases are synthetic (the fictional "Dr. Synth" universe) — see `Demo/`.*

## Before you start

- macOS 13 or later, and `Kestrel Surgical.app` in `/Applications`.
- If the app was downloaded/copied from a build machine, run this once in Terminal:

```bash
xattr -cr "/Applications/Kestrel Surgical.app"
```

- No internet needed at any point. If a step does not match what this script says, see the last section.

---

## Part 1 — First launch (once)

1. Launch the app. The first-launch sheet appears: **3 steps**.
2. **Choose your language** — click English or Español; notice the sheet itself re-renders in that language. Click **Next**.
3. **Privacy, in plain words** — three statements. Nothing to configure. Click **Next**.
4. **See it work** — click the button. The sheet closes onto the main window with the synthetic sample dictation already loaded.

*Expected: the main window shows a three-step strip (Dictate · Review · Output) and the dictation field contains the sample beginning "This is Dr. Synth dictating."*

## Part 2 — The core loop, three times through

### Case 1 — implants, coding with a modifier

5. Click **Load Demo…** (top right) → **Bilateral breast augmentation**. The dictation field fills.
6. Under the field, the indicator reads **"Library match: Augmentation mammoplasty"** (green).
7. Press **⌘⏎** (or Parse → Review). The Review screen shows editable fields; left pane fields, right pane refusals/coding/live note.
8. In the **CPT suggestions** card, approve `19325-50` with the toggle (the rationale states why modifier 50 applies). The note preview (bottom right) is live.
9. Press **⌘⏎** (Generate Note). The Output screen shows the finished operative note, the approved code, and the **teaching copy** with its risk badge. The identifiers you saw in the dictation — name, SSN, phone — are replaced with fictional surrogates (the redaction report below lists what was scrubbed). The badge reads **D · supervised export**: capitalized terms the de-identifier will not guess about ("Preoperative", "Mentor", …) are left in as **review candidates** for a human — the count is in the report line. That badge is the product refusing to promise what it cannot prove.
10. Click **Patient Sheet** — instructions plus a consent explainer. Switch the **Español** segment: the whole sheet, headings included, changes language. Close it.
11. Click **Export PDF…** (or **⌘E**) and save. Because the grade is D, the app first asks you to **acknowledge** the review candidates before anything leaves the machine — click **Acknowledge & Continue**, then save. Open the PDF: paginated, audit line on every page.
12. Press **⌘N** — the app asks before discarding (nothing has been saved yet); confirm, and everything clears back to the Dictate step, ready for the next case.

### Case 2 — laterality the app must ask about

13. **Load Demo…** → **Left carpal tunnel release**. ⌘⏎. Note the **Tourniquet (minutes)** field already parsed ("45").
14. On Review, click the **Laterality** picker (Left / Right / Bilateral) and switch to **Right** — watch the CPT suggestion change its modifier (LT → RT) and the note preview re-render.
15. ⌘⏎ to Output. **Copy Teaching Copy** asks for the same grade-D **acknowledgment**, then puts the scrubbed copy and its redaction report on the clipboard — paste anywhere to see the scrubbed text and the review candidates the report counts (the badge said D, and the copy still carries the flagged terms for a human to clear). ⌘N, confirm.

### Case 3 — the refusal doctrine (the important one)

16. **Load Demo…** → **Left carpal tunnel release** again. ⌘⏎ to Review.
17. In the dictation spirit of ambiguity: click **Back** (⌘←), and in the dictation text change "left carpal tunnel syndrome" to "left and right carpal tunnel syndrome". Press ⌘⏎.
18. *Expected:* Review now shows an orange refusal banner — the note refuses to build without a confirmed side — and the forward button is **disabled with the reason beside it**. This is wrong-site prevention working.
19. Set **Bilateral** in the Laterality picker: the refusal clears and forward enables. ⌘⏎ to Output, then ⌘N (confirm the discard) .

### Cases 4 and 5 — the rest of the kit

20. **Left DIEP flap reconstruction** — a microsurgical narrative; coding carries the laterality modifier.
21. **Septorhinoplasty** and **Right forearm lesion excision** — both show a **CPT refusal with a reason** (component-coded procedures; Kestrel will not invent a plausible code). That refusal is the product being honest; your coder decides.

## Part 3 — The knowledge base

22. Press **⌘K**. The Knowledge Base window opens.
23. Click any suggested question (e.g. the shower/recovery one). *Expected:* a green answer card plus **citations quoted verbatim** from the bundled documents, with document titles and headings.
24. Type a question the corpus cannot answer (e.g. "what dose of amoxicillin for a dog") and press Ask. *Expected:* an orange card — **Kestrel abstains, with the reason**. Dosage questions always abstain. Close the window.

## Part 4 — Help, settings, and the audit trail

25. Press **⌘?** — the Help window, same topics in English and Spanish (segmented picker, top right).
26. Press **⌘,** — Settings → Inference. One field: a local endpoint, default `http://127.0.0.1:8080/v1`, badge "Local only". The field refuses to save anything that is not a loopback address on this Mac — there are no cloud options, and none can be configured. Click **Test Connection**: it reports no server answered — *and says that is expected*; nothing in the product depends on it.
27. Optional, Terminal:

```bash
tail -3 ~/Library/Application\ Support/Kestrel\ Surgical/audit/entries.jsonl
```

Each line is one recorded action — exports (.txt, PDF, patient sheets) and clipboard copies each write their own entry, counts only, no patient data. Try editing a character in that file with a text editor and exporting again: the app reports the audit log needs attention (exact finding) and refuses to extend it. Undo your edit.

---

## If something does not match

| What you see | What it means |
|---|---|
| "App is damaged" on launch | quarantine flag — run the `xattr` command above |
| Dictation button shows a refusal | mic permission or no on-device recognition — type instead; expected on some machines |
| No green library match | the procedure name is missing from the text — pick it on the Review screen instead |
| Forward disabled | the reason is always printed beside the button; that is a refusal, not a bug |
| Test Connection unreachable | expected when no local server runs |

Anything else: note the step number and what you saw — that feedback is exactly what the pilot wants. `docs/USER-GUIDE.md` covers the same ground in more depth.
