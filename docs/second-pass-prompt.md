# Second-Pass Prompt — Independent Re-Processing of the MXC Engine-Integration Arc

*Handoff for a stronger model/agent. You had no part in the first pass: treat every conclusion in the artifacts below as a **hypothesis to re-verify, not a fact to inherit**. Your value is independence — disagree with evidence wherever the first pass got it wrong. The first pass already corrected itself twice in-flight (it refuted its own O(N²) cost mechanism; it refuted its own "cheapest borrow" OpenAPI claim via PoC); a third set of eyes is expected to find at least one more material correction.*

## What exists (read as CLAIMS, in this order)

1. [docs/engine-comparison.md](engine-comparison.md) — MXC's position among timoni/KubeVela/K0rdent; the consolidated gain list; the cannot-take list; the PoC results table; cuex internals; the estate-continuity thesis.
2. [docs/poc-reports.md](poc-reports.md) — the three adversarial PoC reports (timoni plane, cuex warm evaluator, parameter→OpenAPI), with commands and numbers.
3. [docs/fix-phase-prompt.md](fix-phase-prompt.md) — the remediation plan (Phases 0–6): the first pass's *executable* conclusions, including its own PoC amendments.
4. [docs/adapter-design-review.md](adapter-design-review.md) + [docs/perf-design-comparison.md](perf-design-comparison.md) — the adapter findings and the corrections pass that settled them.
5. [docs/EXPORT_PERFORMANCE.md](EXPORT_PERFORMANCE.md) + [docs/ADAPTER_PERFORMANCE_TODO.md](ADAPTER_PERFORMANCE_TODO.md) — the measured cost model and failure catalogue.

## The first pass's verdicts — attempt to refute each

These are the claims your mission §1 re-verifies. Reproduce the experiments ([docs/poc-reports.md](poc-reports.md) carries the commands and numbers); where your numbers differ, investigate the difference before choosing a winner.

| Claim (first pass) | Verdict | What changed |
|---|---|---|
| "timoni plane = cheap spike" | **survives-with-conditions** | `file://` local modules are first-class — the OCI-only threat is refuted; vet 0.12 s / build 0.45 s fully offline; values land, defaults carry. **P1 rule:** `images.cue` static digests make tag-only overrides ship wrong-digest refs (`nginx:1.41.0@sha256:<stale>`); MXC must emit the full repository+tag+digest triple or leave images to module defaults. Plus `timoni mod vet` in CI (a bad module name passes bundle-vet but fails build). Effort: plane small; module family medium-optional. |
| "cuex warm process kills the ~6 s floor" | **mechanism confirmed / import heavy** | Plain cue-go on the real demo package: load 121 ms once, then 20 µs–0.7 ms per expression vs 0.15–0.3 s per fresh CLI process (scale caveat, honestly noted — small target; extrapolation rests on the measured fixed-load model). cuex standalone: provider roundtrip works with no KubeVela context — but 398 modules, replace-block replication mandatory, cue pinned 0.14.1, ~12.6 ms per provider call. **Recommendation narrowed: warm evaluator = plain cue-go; cuex only for provider side-effects.** |
| "parameter→OpenAPI = cheapest borrow" | **refuted as stated; survives-with-conditions** | Three-part refutation: the exporter recipe doesn't exist in any justfile (generated files are orphans — command drift); `#AppIdentity`'s `if context != _|_` bridges hard-block OpenAPI export identically on cue 0.17 and 0.18 (transitively `#App`/`#Cluster`/`#Defaults`); `#Network` hollow on 0.17, faithful on 0.18. Conditions: bridge-free export views (fix-phase item 1.9), cue ≥ 0.18, recreate the exporter recipe. |

Bonus finding to verify: full-tree export fails on incomplete adapter constraint values (`adapters.kluctl.cluster.clusterName`) — the expression-export discipline is mandatory, not stylistic.

## Your mission, in order

### 1. Re-verify the load-bearing claims — from code and upstream sources, not from the first pass's prose

- **The cost model and warm-process conclusion.** EXPORT_PERFORMANCE's ~6 s fixed load per `cue` process; PoC B confirmed the *amortization mechanism* only on a small demo target (load 121 ms once, then µs–ms per expression vs 0.15–0.3 s per fresh CLI process). **Confirm or refute at scale** on a real cluster model (cluster-home or an equivalent large closure): one Go process, load once, evaluate multiple expressions; compare against repeated CLI invocations.
- **The PoC verdicts.** Reproduce: PoC A (timoni `file://` bundles; the image-digest false-pair rule — override only the tag on a module with static `images.cue` digests and inspect the rendered reference); PoC C (`#AppIdentity` bridge comprehensions blocking `--out openapi`; `#Network` hollow on cue 0.17 vs faithful on 0.18); the cuex accounting (module count, the replace-block trap, cue pinned 0.14.1, per-provider-call cost).
- **The positioning claims.** MXC-upstream-of-all-engines; the estate-continuity axis (one parameter graph across locations/clusters/non-cluster surfaces — verify no engine covers it); the cannot-take list (spot-check at least two entries against the actual sources).

### 2. Close the caveats the first pass left open

- KubeVela's exact CNCF maturity level (sandbox vs graduated) — from kubevela sources/community, not memory.
- The `vela/op` workflow operator inventory and per-version `context` variable list (clone `kubevela/kubevela` + `kubevela/pkg` as needed — the cuex provider architecture, definition `parameter:` format, and `vela-templates/definitions/` are already verified).
- K0rdent template/MultiClusterService field shapes — verify against the vendored Mirantis schemas in `schema/fetched/` and current k0rdent sources.
- OpenAPI **defaults/enums** fidelity on cue ≥ 0.18 (PoC C observed none surviving in `#Network` — check whether disjunction defaults and enums can round-trip at all in this exporter generation).

### 3. Do the design work the first pass only sketched

- **Item 1.9 — bridge-free export views:** a concrete restructure design for `#AppIdentity` (the `if context != _|_` bridges behind a projection) that unblocks both per-definition OpenAPI and the KubeVela definition factory. Include the alias-window plan per the phased-deprecation pattern.
- **Definition-factory emission:** stack `contextSchema` → definition `parameter:` block, projection CUE → `output:` template — a worked example on one real mxc-library-style stack.
- **timoni plane contract:** what `module/adapters/timoni/` emits (bundle.cue per cluster, per-instance values), where the image-triple rule is enforced (schema layer? projection?), and the dev (`file://`) vs published (`oci://`) mode split.

### 4. Amend the plan where your findings disagree

The fix-phase prompt is a living document. Mark each PoC-amended claim confirmed/refuted/amended-with-your-evidence and rewrite affected work items. Do not rewrite the whole plan unless your findings demand it — a dated delta section is acceptable.

## Environment facts (verify, don't assume)

- Egress is proxied: `github.com`, `api.github.com`, `raw.githubusercontent.com`, `proxy.golang.org` reachable; tool marketing sites 403 — always use the repos as source of truth. `/tmp` scratch from the first session (timoni/kubevela clones) may not persist — re-clone what you need.
- Toolchain present: Go 1.27.3, `cue` CLI (check its version — the repo floor is 0.17; exporter fidelity wants ≥ 0.18), `just`, `jq`/`yq`. timoni binaries are fetchable from its GitHub release assets (goreleaser naming: `timoni_0.38.0_linux_amd64.tar.gz`).
- The MXC repo may be mounted as a submodule checkout without its git dir — git operations (commit/push/history) belong to the human; work tree is read-write unless a task says otherwise. All PoC scratch under `/tmp/poc2-*`.

## Hard rules (restated; verified by the first pass — violate and a documented failure returns)

- Engine defaults stay **concrete tail constants** of the AD-030 merge chain; relocations move ownership, never typing (the AD-031 re-walk/OOM trap).
- Output key shapes stay **byte-stable**; changes go through alias windows (AGENTS.md §10).
- Adapter work rules (ADAPTER_PERFORMANCE_TODO): never enumerate the app inventory inside one app's `files`; never read a field back out of the structure that defines it; never unify `cluster` inside per-app code; presence tests over `//` fallbacks.
- Measure before and after every performance change (EXPORT_PERFORMANCE §4 protocol).
- Catalog pinning discipline: never floating refs; ref embedded in filenames.
- Full-tree export is forbidden (incomplete adapter constraint values fail marshal) — **expression-export discipline is mandatory** (PoC B, E6).

## Deliverables

1. **Verdict amendment table**: each headline claim → confirmed / refuted / amended, with *your own* evidence (paths, numbers, commands).
2. **Closed-caveat list** (the four items in mission §2).
3. **Three design sketches** (bridge-free view; definition factory; timoni plane contract).
4. **Updated docs** — append your reproduction results to `docs/engine-comparison.md`'s PoC section and amend `docs/fix-phase-prompt.md` (or add a dated delta section); update `docs/poc-reports.md` with reproduction notes.
5. **CHANGELOG entry.**

## Anti-rubber-stamp rule

If you confirm everything, you have not done the pass. The first pass found one refuted headline claim and one corrected mechanism inside its own work — hold yourself to the same standard. Report where you *looked hard and found agreement* (that is evidence too), and flag anything you could not verify and why. Where the first pass's numbers and yours differ, investigate the difference before choosing a winner — then say which one stands.
