# Kestrel Surgical — Quickstart

*One page. First note in 90 seconds. No setup, no account, no network.*

## 1. Install (once)

```bash
xattr -cr "/Applications/Kestrel Surgical.app"
```

(If the app has not been copied to /Applications yet, do that first. macOS 13+.)

## 2. First note (90 seconds)

1. Launch **Kestrel Surgical**. Walk the three onboarding screens (language → privacy → done).
2. On the Dictate screen open **Load Demo…** and pick **Bilateral breast augmentation**.
3. Press **⌘⏎** — the parse lands on the Review screen. Approve the CPT suggestion (toggle, top right).
4. Press **⌘⏎** again — the built note is on the Output screen with the teaching copy and its risk grade beside it.
5. Press **⌘E** (or Export PDF…) and save.

That is the whole loop: dictate → review → output. Real cases: type or dictate instead of loading a demo.

## 3. Two things worth knowing immediately

- **A disabled forward button always says why.** The sentence beside it names the fix (usually: set the side, or name the procedure). Kestrel refuses rather than guesses — that is the product working, not failing.
- **⌘K asks the knowledge base.** Patient-education answers, quoted verbatim with citations, or an honest abstention. ⌘? opens help in English or Spanish.

## 4. Where things live

- Exports go where you save them (.txt and PDF both carry the de-ID report as the audit footer).
- The tamper-evident export audit trail: `~/Library/Application Support/Kestrel Surgical/audit/`.
- Full guides: `docs/USER-GUIDE.md` (surgeons), `docs/OPERATOR-MANUAL.md` (install and maintenance), `docs/SECURITY.md` (architecture).
