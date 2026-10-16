# Mission journal — Endpoint Client, Mission 2.2 (2026-10-16)

Executor: atomic agent (delegated worker) · Mode: delegated implementation
(the plan is the execution graph; gate = `swift build` + `swift run
surgeon-checks`, all green at 252)

Assistant-workflow: goal-ledger amend-chain (run 305d2e75-fded-4a85-a7bf-c6b5aa766632)
Assistant-duration: ~40m converged, estimated 90m (20:00 → 20:40 local / 03:00Z → 03:40Z)
Assistant-verification: swift build passed (SurgeonKit, KestrelSurgicalApp, surgeon-checks targets, `nice -j 2`): zero errors; zero warnings from new code (pre-existing CheckRunner/CasesView warnings and the onnxruntime dylib linking note untouched)
Assistant-verification: swift run surgeon-checks terminal passed: Executed 252 checks, 0 failures (240 existing + 12 EndpointClientChecks), run TWICE on the final tree (plus two earlier full green runs during bring-up)
Assistant-verification: mutation drill ×3, each a real edit, a real gate run, and a real restore — (a) loopback seam refusal disabled in the client (`case .failure` → proceed with the raw endpoint) → 1 red (testNonLoopbackEndpointsRefusePreFlightAtTheSeam); (b) consent guard bypassed (`guard granted` → `if false`) → 1 red (testConsentGatesEveryCallBeforeAnySocket); (c) message content leaked into the audit detail (`;leak=<request body>` appended to the model label on the success path) → 1 red (testEveryCallCommitsAContentFreeAuditEntry) — restored green (252/0) after each; the client file was diff-verified byte-identical to its pre-drill state after the last restore

## What was built

**`Sources/SurgeonKit/EndpointClient.swift`** (new) — the mission's core:
- `EndpointClient` — the OpenAI-compatible chat client. `chat(model:messages:
  temperature:)` POSTs `{endpoint}/chat/completions` with a body of EXACTLY
  `{model, messages, temperature}` (messages as `{role, content}` pairs; no
  streaming this mission) and returns `choices[0].message.content`; `probe()`
  is the `GET {endpoint}/models` reachability check. Timeouts: 10 s chat /
  4 s probe (bounded, honest about running out).
- Loopback-only at the EXISTING seam: every URL routes through
  `InferenceProvider.validatedEndpoint`; the seam's refusal sentence is
  forwarded verbatim; URL composition lives in `InferenceProvider.chat
  CompletionsURL` (new, beside `modelsProbeURL`, same trailing-slash rule).
  Two paths around the seam are closed in the session itself: redirects are
  NEVER followed (a `URLSessionTaskDelegate` answers nil, so a 3xx surfaces
  as its own honest non-2xx status — one request on the wire, never a second
  connection to anywhere) and `connectionProxyDictionary` is emptied (a
  system proxy would be a network path around the validated loopback
  address).
- `ModelConsentStore` — the consent gate: pinned UserDefaults keys (the
  ProviderKeys/OnboardingKeys convention), injected defaults; absent =
  refused (nothing composed, no socket), `grant(at:)` persists with its
  recorded instant, `withdraw()` is immediate and total. The client checks
  consent BEFORE the endpoint is even parsed — the constitution's order.
  One constant refusal sentence, pinned.
- Content-free audit: a new `AuditEventKind.modelCall`. EVERY attempt
  (probe and chat, success and failure) commits one entry —
  `endpoint=host:port;model=<id|probe>;requestBytes=N;responseBytes=M;
  outcome=<label>` (ok / refused / connection-refused / timeout /
  http-<code> / malformed / no-status) — labels and counts only, in the
  house `key=value;…` shape. The audit store is a REQUIRED constructor
  argument: an endpoint call that cannot be audited does not happen. A
  store refusal surfaces as `.auditRefused` — an unaudited call is
  reported as refused, never as success. Failed calls still audit (the
  engine-down shape leaves a `connection-refused` entry with the composed
  request bytes and zero response bytes).
- Honest errors: connection refused, non-200 (code named), malformed
  body, and timeout each a DISTINCT sentence (English core vocabulary,
  rendered verbatim by callers — the precedent the engine's refusals and
  the probe URL set).

**`Sources/SurgeonKit/InferenceProvider.swift`** — `chatCompletionsURL(for:)`
beside `modelsProbeURL`, same validation gate and trailing-slash rule.

**`Sources/SurgeonKit/AuditLog.swift`** — the `modelCall` kind (stable raw
value), documented content-free by contract.

**`Sources/SurgeonKit/AppChrome.swift`** — eight new consent keys (title,
caption, granted/absent state, grant/withdraw + helps) in EN and ES; the
three probe-error keys the client now owns (settingsBadURL,
settingsNoStatus, settingsUnreachableSuffix) retired — their doctrine
("expected when no local engine is running; the product works fully
without it") moved into the client's own connection-refused sentence.

**`Sources/KestrelSurgicalApp/ProviderPaneView.swift`** — Test Connection
drives the REAL SurgeonKit client (`ProviderProbe` now owns presentation
only; the app layer performs no networking of its own — no URLSession
remains in the file); a new consent section states the gate plainly and
offers Grant/Withdraw against `.standard` defaults; success sentences stay
localized chrome, client refusal sentences render verbatim as data.

**`Sources/surgeon-checks/EndpointClientChecks.swift`** (new) — the
12-check suite plus the check-owned REAL mock loopback server (POSIX
sockets: bound to 127.0.0.1 on an ephemeral port, SO_REUSEADDR,
poll-driven accept, serial serving, read deadlines, `Connection: close`;
records every request's method/path/headers/raw body bytes; a nil handler
result holds the connection OPEN in silence — the shape that runs out the
caller's clock). The gate NEVER depends on the operator's engine (down on
127.0.0.1:8080 today) and never fakes engine-up.

**`Sources/surgeon-checks/AgentPipelineChecks.swift`** — the 2.1
no-conformor scan's allowlist gained `surgeon-checks/EndpointClientChecks.
swift` (one line, comment updated): the endpoint suite needs to NAME the
seam to pin that the client gains no conformor. The scan's intent is
unchanged — no production file may mention the seam, and the client file
does not.

**`Sources/surgeon-checks/main.swift`** — the suite registered.

## Decisions taken (and why)

1. **Consent before seam.** Both are pre-flight; the order is the
   constitution's ("no network path… consent-gated"): without consent,
   nothing is even parsed. The seam battery therefore grants consent
   first — the check pins the seam's sentence, not an interleaving.
2. **Pre-flight refusals are audited too** (outcome `refused`, zero
   bytes). The contract says every call logs its outcome, and a refused
   attempt IS an outcome; logging it costs nothing and keeps the trail
   complete. Unparseable endpoints audit `endpoint=-`, never a guess.
3. **Probe audit entries carry the literal label `probe`** as the model
   id. The probe names no model by design; inventing a placeholder id
   (or omitting the field) would have been a silent schema fork.
4. **Request bytes = the composed HTTP body's byte count; response
   bytes = the response body's byte count.** The counts the audit
   carries are measured on the wire (the check re-measures them at the
   mock and byte-compares against the audit file).
5. **An unaudited call is reported as refused** (`.auditRefused`), even
   if the HTTP call itself succeeded — G5 says consent+audit present on
   EVERY endpoint call; a success the trail cannot record is a
   violation, not a success. Strictest honest reading; documented on
   the error case.
6. **Timeouts: 10 s chat / 4 s probe** — a chat call may run a real
   inference; the probe is reachability. Both configurable via
   `Configuration` (the timeout check uses 1 s to keep the gate fast).
7. **Redirects answered with nil (never followed), not validated.**
   Following ANY redirect — even to another loopback address — would be
   a second connection the seam never vetted; not following is the
   smallest honest rule. The 3xx status surfaces with its own sentence
   naming the code and stating the doctrine.
8. **Session per attempt** (`URLSessionConfiguration.ephemeral`, empty
   proxy dictionary, no-redirect delegate, invalidated after the call) —
   endpoint calls are rare (one click); an ephemeral session guarantees
   no cached, proxied, or redirected state can outlive a call.
9. **Errors map to five outcome labels** in the audit (`refused`,
   `connection-refused`, `timeout`, `http-<code>`, `malformed`; plus
   `no-status` for a non-HTTP answer) — labels and counts only, so the
   trail stays greppable and content-free by construction.
10. **The three retired chrome keys** (settingsBadURL, settingsNoStatus,
    settingsUnreachableSuffix) were used only by the app-layer probe
    path the client replaced; their doctrine moved into the client's
    English sentences, which the pane renders verbatim as data. Dead
    keys would drift; they were removed, and the parity gate stayed
    green.

## Verification trail

- `nice -n 10 swift build` (targets: SurgeonKit, KestrelSurgicalApp,
  surgeon-checks; `-j 2`): zero errors, zero new-code warnings.
- `nice -n 10 swift run surgeon-checks`: **Executed 252 checks,
  0 failures** (240 existing untouched + 12 EndpointClientChecks), run
  twice on the final tree — both green.
- Mutation drill ×3 (see the verification trailers above): each break
  was a real edit, each red a real gate run, each restore a real green
  run; after the last restore the client source was diff-verified
  identical to its pre-drill state.
- Operator resource law: every build/check `nice -j 2`, one at a time,
  never in parallel; machine idle at start (90% memory free, no engine
  running — verified before the first build).
- NOT RUN, stated honestly: the live Test Connection demo against the
  operator's engine (127.0.0.1:8080 is DOWN today — the gate proves the
  client against the check-owned real mock loopback server, never a
  simulation of engine-up; run the demo the day the engine is up), and
  the interactive GUI click-through of the pane (human demo step; every
  path it exercises is check-pinned, per the wave convention).
