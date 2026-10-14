# Mission — Procedure Library 10 → 50 (surgical data spine)

Repo: `~/KimiK3_Nvidia/kestrel-surgical` (branch `main`, clean, `6839bd3`)
Date: 2026-10-13 · Executor: atomic agent · Supervisor gate: `swift run surgeon-checks` all green.

## Purpose

Grow `ProcedureLibrary.all` from 10 to exactly 50 plastic & reconstructive
procedures, each with correct documentation flags. The library is the spine
of parsing, note-building, and CPT assist — errors here are product errors,
so the table below is AUTHORITATIVE: implement it exactly; change nothing
outside it without journaling why.

## Doctrine

- **CPT codes appear ONLY where this table lists one.** An empty cptCode is
  not a gap to fill — it is the "component/variant-coded, human decides"
  refusal the product is built on. NEVER invent or "complete" a code.
- Synonyms must be lowercase, distinct from other procedures' keys, and
  include the abbreviations clinicians actually dictate (listed per row).
- Laterality: hand/breast unilateral structures = `.required` unless the
  procedure is by nature bilateral-optional (marked). Midline = `.none`.
- Implant/tourniquet flags exactly as the table states.
- `id` kebab-case, unique, stable forever (notes reference them).

## The 40 additions (rows 11–50; rows 1–10 already exist)

| # | id | name | synonyms | region | laterality | implant | tourn. | cpt |
|---|---|---|---|---|---|---|---|---|
| 11 | brow-lift | Brow lift | forehead lift, browlift | Forehead | none | n | n | 67916 |
| 12 | gynecomastia-excision | Gynecomastia excision | gyno excision, gynecomastia surgery | Breast | none | n | n | 19300 |
| 13 | breast-implant-removal | Breast implant removal | implant removal, explantation | Breast | required | n | n | 19328 |
| 14 | tissue-expander-breast | Breast tissue expander insertion | tissue expander, expander placement | Breast | required | y | n | 19357 |
| 15 | free-flap-breast | Free flap breast reconstruction | diep flap, diep, free flap breast, siea flap | Breast | required | n | n | 19364 |
| 16 | pedicled-tram-flap | Pedicled TRAM flap | tram flap, pedicled tram | Breast | required | n | n | 19367 |
| 17 | latissimus-flap-breast | Latissimus dorsi flap breast | lat flap, latissimus flap | Breast | required | n | n | nil |
| 18 | split-thickness-skin-graft | Split-thickness skin graft | stsg, split thickness graft, skin graft | Skin | optional | n | n | 15100 |
| 19 | full-thickness-skin-graft | Full-thickness skin graft | ftsg, full thickness graft | Skin | optional | n | n | nil |
| 20 | local-adjacency-flap | Local flap reconstruction | local flap, rotation flap, advancement flap | Skin | required | n | n | nil |
| 21 | regional-flap | Regional flap reconstruction | regional flap, pedicled flap | Skin | required | n | n | nil |
| 22 | mohs-reconstruction | Mohs defect reconstruction | mohs repair, mohs reconstruction | Skin | required | n | n | nil |
| 23 | scar-revision | Scar revision | scar excision, scar revision surgery | Skin | required | n | n | nil |
| 24 | burn-debridement | Burn debridement | burn excision, debridement of burn | Skin | optional | n | n | nil |
| 25 | trigger-finger-release | Trigger finger release | trigger finger, a1 pulley release | Hand | required | n | n | 26055 |
| 26 | dupuytren-fasciectomy | Dupuytren fasciectomy | dupuytren release, palmar fasciectomy | Hand | required | n | n | 26123 |
| 27 | ganglion-cyst-wrist | Wrist ganglion excision | ganglion cyst, ganglion excision | Hand | required | n | n | 25111 |
| 28 | flexor-tendon-repair-hand | Flexor tendon repair hand | tendon repair, flexor tendon repair, fcr repair | Hand | required | n | n | nil |
| 29 | extensor-tendon-repair-hand | Extensor tendon repair hand | extensor tendon repair, mallet repair | Hand | required | n | n | nil |
| 30 | hand-fracture-orif | Hand fracture fixation | orif hand, metacarpal fracture fixation, phalanx fracture fixation | Hand | required | n | n | nil |
| 31 | syndactyly-release | Syndactyly release | web release, syndactyly surgery | Hand | required | n | n | nil |
| 32 | fingertip-reconstruction | Fingertip reconstruction | fingertip flap, volar v-y flap | Hand | required | n | n | nil |
| 33 | nail-bed-repair | Nail bed repair | nail repair, nailbed repair | Hand | required | n | n | nil |
| 34 | otoplasty | Otoplasty | ear pinning, ear setback | Ear | optional | n | n | 10520 |
| 35 | ear-reconstruction | Ear reconstruction | auricular reconstruction, ear recon | Ear | optional | n | n | nil |
| 36 | excision-lipoma | Excision of lipoma | lipoma excision, lipoma removal | Skin | required | n | n | nil |
| 37 | excision-epidermal-cyst | Excision of epidermal cyst | cyst excision, epidermoid cyst removal, sebaceous cyst excision | Skin | required | n | n | nil |
| 38 | cleft-lip-revision | Cleft lip revision | cleft lip repair revision, lip revision | Face | optional | n | n | nil |
| 39 | cleft-palate-revision | Cleft palate revision | palate revision, cleft palate repair revision | Face | none | n | n | nil |
| 40 | forehead-reconstruction | Forehead reconstruction | forehead flap, forehead defect closure | Forehead | none | n | n | nil |
| 41 | cheek-reconstruction | Cheek reconstruction | cheek flap, cheek defect closure | Face | optional | n | n | nil |
| 42 | nose-reconstruction | Nasal reconstruction | nasal defect closure, nasal flap | Nose | none | n | n | nil |
| 43 | lip-reconstruction | Lip reconstruction | lip flap, vermilion advancement | Face | optional | n | n | nil |
| 44 | eyelid-reconstruction | Eyelid reconstruction | eyelid flap, lid reconstruction | Eyelids | optional | n | n | nil |
| 45 | thigh-lift | Thigh lift | thighplasty, inner thigh lift | Thigh | required | n | n | nil |
| 46 | arm-lift | Arm lift | brachioplasty, arm reduction | Arm | required | n | n | nil |
| 47 | buttock-lift | Buttock lift | gluteal lift, belt lipectomy lower | Trunk | none | n | n | nil |
| 48 | fat-grafting-face | Facial fat grafting | fat transfer face, lipofilling face | Face | optional | n | n | nil |
| 49 | fat-grafting-breast | Breast fat grafting | fat transfer breast, lipofilling breast | Breast | optional | n | n | nil |
| 50 | port-placement-chemo | Port placement for chemotherapy | port-a-cath, chemo port, port insertion | Trunk | optional | y | n | nil |

Laterality legend: required / optional / none map to `LateralityKind`.
`tourn.` column: `y` only where marked (all rows above are `n` — tourniquet
stays with carpal tunnel and future hand-list additions; do not invent).

## Checks (add `// MARK: - Library 50`; register every one in `__checkSet`)

1. `testLibraryCarriesExactlyFiftyProcedures` — `all.count == 50`.
2. `testLibraryIdentifiersAreUnique` across all 50.
3. `testLibraryKeysAreCollisionFree` — every name+synonym key (folded) maps
   to exactly one procedure (catches "tissue expander" style collisions).
4. `testSpotLookupsAcrossTheForty` — at least 10 lookups across new rows
   (e.g. "diep", "trigger finger", "stsg", "brachioplasty", "ear pinning",
   "gyno excision", "chemo port", "lipoma removal", "dupuytren release",
   "forehead lift") resolve to the correct `id`.
5. `testCodedVersusRefusedCounts` — count of non-nil cptCode in `all` equals
   the count of rows with a code in the tables (existing 10 + this table's
   non-nil rows; compute from the table, assert the exact integer).
6. `testNoLateralityLeaksIntoMidlineProcedures` — every `.none` laterality
   row refuses a dictated side at note-build time (pick 3: brow lift,
   abdominoplasty, rhytidectomy → builder renders "Not applicable").

## Definition of Done (verify yourself, in order)

1. `swift build` — zero errors, no new warnings.
2. `swift run surgeon-checks` — ALL green; count 83 + 6 = 89.
3. Table implemented row-for-row; any deviation journaled with reason.
4. Journal appended; NO git commit (supervisor commits).
