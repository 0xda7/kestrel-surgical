# Kestrel Surgical — Pilot Onboarding

*Unattended onboarding for design partners: ≈15 minutes hands-on, one
Mac, no network, no account, no real patient data at any step. Terms:
`docs/DESIGN-PARTNER-ONE-PAGER.md` (data-free pilot).*

## 0. What arrives, what you need

You receive the kit: `Kestrel Surgical.app` (1.0.0-rc1, universal —
Apple Silicon and Intel, ad-hoc signed), the five-case demo folder
(`Demo/`), and this docs suite. You need macOS 13 or later; a
microphone is optional (typing always works). Internet is never needed.

## 1. Install (once, ≈3 minutes)

1. Copy `Kestrel Surgical.app` to `/Applications`.
2. Clear the quarantine flag once in Terminal (the app is ad-hoc signed;
   no Developer ID account is involved):

   ```bash
   xattr -cr "/Applications/Kestrel Surgical.app"
   ```

3. Launch. First launch shows a three-step onboarding — language
   (English/Español), privacy in plain words, and a sample tour — then
   drops you on the Dictate step. It runs once per machine.
4. If you ever want that first-launch tour again for a colleague:

   ```bash
   defaults delete com.northlatch.kestrel-surgical 2>/dev/null; true
   ```

   (Onboarding returns on next launch; the audit trail on disk is
   untouched.)

If launch says "App is damaged", re-run the `xattr` command in step 2 —
that is the quarantine flag, the one install friction an unsigned-
account build has.

## 2. Walk the product (≈10 minutes, unattended)

Work through `docs/DESIGN-PARTNER-DEMO.md` end to end. It exercises the
whole product with the five synthetic in-app cases:

| Load Demo… case | What it shows |
|---|---|
| Bilateral breast augmentation | implants + lot numbers; CPT approval with the bilateral modifier (50); grade-D export acknowledgment |
| Left carpal tunnel release | required laterality, tourniquet field; LT→RT modifier switch; teaching-copy acknowledgment |
| (edited to "left and right…") | the refusal doctrine: forward disabled with the reason beside it |
| Left DIEP flap reconstruction | microsurgical narrative; laterality-modified code |
| Septorhinoplasty / right forearm lesion | CPT **refusals with a reason** (component-coded) |

…plus the knowledge base (citations verbatim, abstention with a
reason), Help (⌘?) in both languages, the loopback-only inference
setting, and the on-disk audit trail (including what happens when you
try to edit it — the app refuses with the exact finding; undo your
edit).

**If any step does not match what the script says: note the step number
and what you saw.** That is not a failure of your pilot — that
mismatch is exactly the feedback this pilot exists to collect (§4).

## 3. First week on your own words — synthetic only

The pilot stays data-free: compose dictation in the *shape* of your real
cases but with **no real identifiers** — fictional names, the demo
kit's fictional universe as a model. Type or paste it into the dictation
field; the pipeline is deterministic, so pasted text behaves exactly
like the demo files. Two things to expect:

- **Refusals are the product working.** When forward navigation is
  disabled, the reason is printed beside the button and names the fix
  (usually laterality or an unrecognized procedure — the library covers
  50; a name the library does not know never maps to the nearest
  match).
- **Everything stays on the Mac.** Exports and clipboard copies append
  counts-and-labels-only entries to the local audit trail; no note text
  leaves the machine and nothing is transmitted anywhere, ever.

## 4. The weekly feedback loop (manual — by design)

The product has no telemetry, analytics, or crash reporting, so nothing
is collected behind your back — which means your email is the feedback
channel. One email per week, ≈15 minutes, to
opensource@northlatchlabs.com:

- **Subject:** `Pilot — <practice> — week N`.
- **What to send, numbered:**
  1. Demo/pilot steps that did not match (step number from the script +
     what you saw).
  2. Refusals that felt wrong — quote the refusal text on screen and
     *paraphrase* the dictation that triggered it.
  3. Procedure gaps: procedures you dictate that the 50-procedure
     library does not recognize.
  4. Patient-sheet quality, especially the Spanish sheets (reading
     level, missing instructions).
  5. Audit notices, if any — paste the alert text verbatim; if it
     offers **Repair Interrupted Write**, that is the verified
     history-preserving recovery and safe to click; any other finding,
     send it to us before touching the files.
- **What never to send: PHI.** Describe, don't paste. Lines from
  `~/Library/Application Support/Kestrel Surgical/audit/entries.jsonl`
  are counts and labels only and safe to paste; note text is not.

**What happens next:** Northlatch triages the email, fixes land behind
the 179-check gate (`swift run surgeon-checks`), and you receive a
rebuilt app bundle plus a note of what changed. What will *not* happen:
features promised verbally — anything you are told is coming will appear
in the release notes of a build you can run, or it is not coming.

## 5. Contact points

| Need | Where |
|---|---|
| Pilot feedback, questions, everything | opensource@northlatchlabs.com |
| Security issues | opensource@northlatchlabs.com — see `docs/SECURITY.md` |
| Audit "needs attention" alert | read the finding; if it offers the interrupted-write repair, that is verified — otherwise email us the text |
| Day-to-day how-to | `docs/USER-GUIDE.md` (5-minute read), `docs/QUICKSTART.md` (90 seconds) |
| Install, backup, troubleshooting | `docs/OPERATOR-MANUAL.md` |

## 6. The boundaries, stated up front

- Synthetic cases only until a written review with Northlatch says
  otherwise; real dictation never leaves your Macs and we never receive
  it.
- The app runs trial-equivalent for the pilot — there is no license file
  to configure; the pilot runs on a written evaluation agreement (the
  full EULA is in legal review).
- Advisory positioning: the surgeon reviews and signs everything; CPT
  suggestions are advisory. Not a medical device.
- Single macOS user, per-machine state — no multi-user sharing.
- The shipped de-identification path is the deterministic rules engine;
  the ONNX NER model is landed behind a seam and exercised by the check
  gate, but it is not in the product path yet.
- The app is ad-hoc signed, not notarized (that waits on a Developer ID
  account); the one-line `xattr` install step is the entire cost of
  that, and nothing in the product depends on notarization.
