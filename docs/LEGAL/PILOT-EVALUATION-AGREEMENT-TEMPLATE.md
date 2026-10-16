# Kestrel Surgical — Pilot Evaluation Agreement (Template)

> **STATUS: ENGINEERING TEMPLATE — NOT LEGAL ADVICE.** Drafted to match the
> product's shipped, check-pinned behavior. Have qualified counsel review and
> adapt before signature. Placeholders appear in [BRACKETS]. Version 2026-10-16.

**Parties**

- **Vendor:** [LEGAL ENTITY NAME], [ADDRESS] ("Vendor")
- **Pilot Practice:** [PRACTICE LEGAL ENTITY NAME], [ADDRESS] ("Practice")

**Effective Date:** [DATE] · **Pilot Term:** [90 DAYS] unless extended in writing

---

## 1. Purpose

Practice will evaluate **Kestrel Surgical** (the "Software"), a macOS application
that assists surgeons with dictation-to-structured-operative-note drafting,
coding suggestions, patient instructions, and de-identified teaching copies.
The pilot exists to evaluate usability, workflow fit, and output quality in
Practice's real environment.

## 2. License Grant & Scope

Vendor grants Practice a limited, non-exclusive, non-transferable,
**no-charge evaluation license** for up to [N] seats during the Pilot Term,
solely for internal evaluation. The Software is licensed, not sold.

## 3. Clinical Role — The Binding Truth

Both parties acknowledge and agree:

1. **The Software is not a medical device** and is not FDA-cleared or approved
   for any diagnostic or treatment purpose.
2. **The surgeon is the final clinical authority.** The Software produces
   drafts, suggestions, and refusals; it never commits anything autonomously.
   Every note, code, and patient document is reviewed, decided, and signed by
   a licensed clinician before any use.
3. **Coding assistance is decision support only.** CPT/ICD suggestions are
   aids; billing decisions and claim submissions are Practice's sole
   responsibility.
4. Practice is responsible for its own regulatory posture, including HIPAA
   obligations, in its use of the Software.

## 4. Data Handling — Local-Only Architecture

1. The Software runs entirely on Practice's Mac(s). **No patient data is
   transmitted to Vendor or any third party by the Software.** Patient records
   are stored encrypted (AES-GCM) on the Practice's machine under a key held
   in that machine's Keychain.
2. Practice retains sole possession and control of all patient data at all
   times. **Vendor receives no patient data and accepts none.**
3. The Software maintains a local, tamper-evident audit trail of exports and
   disclosures on the Practice's machine.
4. Optional model augmentation, if enabled, runs against an endpoint
   **on the Practice's own local network loopback only**; the Software refuses
   non-local endpoints by design.

## 5. Feedback & Improvements

Practice may provide feedback, suggestions, and defect reports. Vendor may use
them freely to improve the Software, provided Vendor does not identify Practice
or its patients in doing so.

## 6. Confidentiality

Each party will hold the other's non-public information in confidence using at
least reasonable care, for [2 YEARS] after the Pilot Term.

## 7. No Warranty; Limitation of Liability

1. The Software is provided **"AS IS" for evaluation**, without warranty of any
   kind, express or implied, including merchantability, fitness for a
   particular purpose, or accuracy of output.
2. To the maximum extent permitted by law, **Vendor's total liability arising
   out of or related to this Agreement shall not exceed [USD $0 / the amount,
   if any, paid by Practice for the pilot]**, and neither party is liable for
   indirect, incidental, special, consequential, or punitive damages, or lost
   profits or revenues.

## 8. Term & Termination

Either party may terminate for any reason on [14 DAYS] written notice.
Sections 3, 6, 7, and 9 survive termination. On termination, Practice may
continue using notes and documents it already exported; Practice's encrypted
case data remains on Practice's machines under Practice's control.

## 9. General

This Agreement is the entire agreement regarding the pilot; amendments in
writing; neither party may assign without consent; governing law
[JURISDICTION]; disputes in the courts of [VENUE].

**VENDOR:** ______________________ Date: ________

**PILOT PRACTICE:** ______________________ Date: ________
