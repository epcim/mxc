# Fix-Phase Prompt — Upstream-Schema Validation Overhaul & Findings Remediation

*Handoff brief for the implementation agent. This prompt consolidates every verified finding from three review passes and defines the strategic goal of this phase. You start cold: read this file top to bottom, then the required reading below, before touching code.*

---

## Mission

MXC is a CUE parameters compiler — **not** a configuration management system, not a Crossplane replacement. Upstream schemas are the source of truth for structure and validation; MXC's own layers add policy defaults and topology. Positioning anchor: MXC's multi-X is **estate-wide configuration continuity** — one parameter graph (IPAM, domains, defaults cascades) shared across locations, clusters, and non-cluster surfaces alike (AWS, Terraform, NetBox) — the axis no engine covers; engines are planes, not rivals. This phase closes the gap between that definition and the implementation:

1. **Every key in `#App` is validated against an upstream schema** wherever upstream publishes one (or is a documented MXC policy field where none exists).
2. **Professional upstream-schema lifecycle**: schemas are fetched and cached for speed and offline reproducibility, or consumed from the online spec when no local pin exists — both first-class modes.
3. **Versioned schemas with per-deployment pinning**: a user deployment may freeze an engine schema (e.g. `fluxcd` at the version their cluster actually runs) while upstream and MXC move on. MXC's own module version is orthogonal — users are expected to run latest MXC; schema pins are their deployment's choice.
4. **Fix all verified findings** from the review passes, in the order given, behind the safety net that makes each fix observable.

## Required reading (in this order)

1. [AGENTS.md](../AGENTS.md) — operational rules, conventions, phased-deprecation pattern, verification checklist. Note: some documented commands (`mxc::validate`, `mxc::build`, `mxc::diff`) do not resolve — fixing that is work item 0.2.
2. [docs/adapter-design-review.md](adapter-design-review.md) — the 21 findings (P1 design-flaw, P1 performance, P2 contract, P3 hygiene, test gaps), blockers B1–B4, and the post-comparison **Corrections** section. Findings 6/7 are corrected there — trust the corrections.
3. [docs/perf-design-comparison.md](perf-design-comparison.md) — conflict verdicts (C1: the O(N²) cost claim is refuted; the pattern is real but sub-second at N≈40), the new `APP_INDEX_EXPR` drift hazard, and the 12-item improvement plan this prompt's Phase 3 follows.
4. [docs/EXPORT_PERFORMANCE.md](EXPORT_PERFORMANCE.md) — measured cost model (~6 s fixed load per `cue` process, ~0.5 s marginal per app, 37–41 apps), execution paths, serialization hazards, **measurement protocol §4** — use it before/after every performance change.
5. [docs/ADAPTER_PERFORMANCE_TODO.md](ADAPTER_PERFORMANCE_TODO.md) — failure catalogue (cycle, stack overflow, cluster unification, forced optional reads) and the rules for adapter work — these are hard constraints, not advice.
6. [docs/engine-comparison.md](engine-comparison.md) — Phase 6's expanded comparison set (timoni, KubeVela, K0rdent, Crossplane) with verified feature inventories, the cuex deep-dive, the estate-continuity positioning, and `#App` integration sketches.

## Hard rules (violating any of these regresses a documented failure)

- **Engine defaults stay concrete tail constants** of the AD-030 merge chain (app > cluster > adapter tail). Typing them into schema blocks reintroduces the AD-031 per-app re-walk/OOM trap (`module/schema/merge.cue:10-14`). Relocations move *ownership*, never *typing*.
- **Output key shapes stay byte-stable** (`helmChart`, `kustomize_overlays`, `vars.yml` contract keys): the real consumers are non-CUE (Jinja, `jq`, committed `.mxc/flux` output, generated `deployment.yml`). Changes go through alias windows per AGENTS.md §10.
- **Adapter work rules** (ADAPTER_PERFORMANCE_TODO): never enumerate the app inventory inside one app's `files`; never read a field back out of the structure that defines it; never unify `cluster` inside per-app code (use the facet); prefer presence tests + soft defaults over `//` fallbacks that force a block.
- **Parallel-path safety** (EXPORT_PERFORMANCE §3): one child writes only its own directory; shared files (aggregators, ns/repo files) promote atomically (tmp + `mv`); owner election stays deterministic (lexicographic tie-break) if moved recipe-side.
- **Deterministic output**: every sort in recipes is `LC_ALL=C sort`; tie-breaks stay byte-identical.
- **Measure, then change** (EXPORT_PERFORMANCE §4): `time cue export -e gateEnabled` (load floor) → one-app export → chunked export, before and after each performance item.
- **Catalog pinning discipline** (`schema/justfile`): never `main|master|HEAD`; ref embedded in filenames; raw artifacts stored for provenance.

## Work items

### Phase 0 — Safety net (lands first, as one PR; nothing else merges before it)

- **0.1 Wire CI to the full gate suite.** `.woodpecker.yml` runs `just -f mxc.just test` — a hand-rolled 7-check subset. Point it at `mxc::test::all` (exists via the root `Justfile`; verified) or make `test` forward to it.
- **0.2 Fix AGENTS.md command drift.** `mxc::validate`, `mxc::build`, `mxc::diff`, `mxc::run`, `mxc::apply` do not resolve in any mount, yet the Key Commands and Verification Checklist mandate them. Re-point at the real recipes or restore them.
- **0.3 Add the missing gates**: adapter-output snapshot test (re-export `demo/cluster-flux/.mxc/flux/apps/**` and diff), golden `vars.yml` comparison for demos, default-drift gate for the app-template pin, render-time regression benchmark (gate expression + one app + full export), expect-fail runner for `module/test` negative fixtures, wire `demo/cluster-flux/check.cue`, and first-ever output assertions for `demo/topology-multicloud` and `demo/cluster-homelab` (neither has any gate today). **Gate integrity fixes (found 2026-12-08 while running the suite)**: (a) `test::all` printed SUCCESS and exited 0 while an inner gate (`test::index`) errored — step failures must fail the suite; (b) `test::index` runs a nested `just -q` from `GIT_ROOT` (the parent repo root) and dies **silently** (exit 1, zero output on both streams — `-q` suppresses even the error) whenever the parent has no Justfile — the gate needs an explicit `--justfile` or a loud failure.
- **0.4 ETA + wall-clock render timeout** in the export recipes (converts hangs into named errors; `03c8aba` removed the counter).

### Phase 1 — Upstream-schema validation completeness (strategic goal 1)

- **1.1 app-template flagship fix**: add the `cue:` block to `schema/catalog.cue:49-54`, run schema convert/sync, unify `helm/app-template/#Projection.output` with the generated type — deletes the largest body of hand-built, unvalidated document structure.
- **1.2 Flux document coverage**: vendor the HelmRepository and Kustomization (kustomize-controller) CRDs into the catalog; unify the emitted documents (`flux/projection.cue:187-197, 299-325, 362-421`); move `HelmRepository interval: "1h"` into an overridable `flux.helmRepository` policy block.
- **1.3 Trust boundary**: vendor the real kluctl HelmChart spec and netbird via the catalog (pinned); stamp remaining hand-written files in `module/schema/external/` with a "hand-written approximation — not vendored" header; delete `schema.bkp/`; remove `module/zzprobe/`.
- **1.4 Kluctl Jinja plane into CUE**: delete the dead `template:`/`flavors:` blocks in `module/adapters/kluctl/vars.yml` (verified zero consumers); migrate live defaults (storage class, TZ, chart pins, kubectl image) into the defaults layer domain-by-domain with `adapter/vars.yml` as the alias window; resolve `pvc.yaml` `storageClassName` from `defaults.k8s.storage.defaultClass` in CUE and delete the Jinja defaults.
- **1.5 Single chart-pin source**: one `#DefaultChart` in the schema layer; `flux`, `argocd`, and the kluctl plane read it (today the `4.6.2` pin lives in three places).
- **1.6 Hoist adapter fallback literals** into the schema layer — `helm/app-template/projection.cue:21,24,60` (`cluster.local` domain, `traefik` ingress class, `TCP` protocol — the last already duplicates `#PortSpec`'s default): one shared constant source, the adapter reads it.
- **1.7 Fix the legacy consumer** — `demo/cluster-standalone/deployment.yml:2-18` is a hand-export with a `../../module` parent traversal (violates the self-contained OCI rule) and renders in no gate: regenerate via the kluctl-plane export or delete it.
- **1.8 `#App` key audit table (deliverable)**: enumerate every key path in `#App`/`#AppIdentity`; for each, its owning upstream schema + version, or "MXC policy" with the AD reference. A key with neither is a finding.
- **1.9 Bridge-free export views**: restructure `#AppIdentity`'s `context`/`contextSchema` bridge comprehensions behind a projection so the app contract becomes exportable — today they hard-block OpenAPI generation of `#App`/`#Cluster`/`#Defaults` (PoC C, 2026-12-08: blocked identically on cue 0.17 and 0.18). The same bridge-free view feeds the KubeVela definition factory (Phase 6) — one restructure, two consumers. Run the exporter on cue ≥ 0.18 (`#Network`-class definitions export faithfully there, hollow on 0.17).

### Phase 2 — Schema versioning & per-deployment pinning (strategic goals 2+3, new capability)

- **2.1 Multi-version vendoring**: the catalog already pins fetch refs and encodes API version in the package path + artifact version in the filename. Extend it so multiple versions of one upstream schema coexist in the vendored closure (e.g. `flux/v2@v1.7.1` and `@v1.8.x` as sibling packages).
- **2.2 Per-deployment pins**: a cluster/location-level pin block (e.g. `defaults.flux.schemaVersion: "v1.7.1"` or a `schemaPins` map) selects which vendored version each engine validates and projects against. Default = latest vendored. A deployment that has not upgraded its cluster Flux freezes the older schema pin — this is the supported state, not an error.
- **2.3 Two acquisition modes, both first-class**: (a) **fetched + vendored** — default; offline, reproducible, CI-safe; (b) **online spec** — when a deployment references a schema version not vendored, resolve against the published upstream spec at compile time, honoring the pinning discipline (never floating refs). Fetched stays the default so air-gapped CI never needs egress.
- **2.4 Upgrade story**: `just mxc::packages::update` / schema-sync respects pins; changing a pin is a visible diff. Document the model in a new AD (see Deliverables).
- **2.5 Demo**: extend `demo/` with two clusters pinning different fluxcd schema versions, compiling side by side (this is also the acceptance test for 2.1–2.3).
- **2.6 Engine-plane schema tracking**: extend the catalog with the engine schemas — KubeVela CRDs (fetchable at `charts/vela-core/crds/` in kubevela/kubevela, pin `v1.11.2`) and timoni per-module `config.cue` (a new `oci` source type, version+digest pinned, per `docs/engine-comparison.md`'s vendoring entries) — so each future plane's values contract is vendored and pinned like every other upstream schema.

### Phase 3 — Performance (follows docs/perf-design-comparison.md items 1–12 — its items 5–6 land in Phase 0 as 0.3/0.4; every item lands behind 0.3's benchmark)

1. Thread the index through chunk children — drop the three redundant `APP_INDEX_EXPR` renders per child (`module/mxc.just:151,467,566`). ~12 s off a 45 s `--jobs 6` run.
2. Dedupe `APP_INDEX_EXPR` into one file and fix the live kluctl drift (the `#app-template` fallback divergence — a correctness hazard, not just perf).
3. Kluctl plane: render once to JSON; derive `vars.yml` with `yq -P` (the only full-plane redundancy).
4. Flux apply/status: reuse `_app-ns` from `_app-resolve`.
5. Move Flux owner election into the recipe — **for simplification and parallel safety, not speed** (comparison C1) — under the three safety conditions.
6. Extend the AD-031 R2 bake to pre-merge the cluster tail + adapter tail for `flux.helmRelease`; collapse the per-app `#MergeDomain` to 2 maps; single CRD typing site.
7. Merge-machinery constants: dedupe `#MergeDomain`'s `_keys` comprehension (`module/schema/merge.cue:73` — a key present at every chain level runs the merge body once per occurrence) and hoist the kluctl adapter's triple `(S.spec & {kustomize: {}}).kustomize != _|_` presence read (`kluctl/projection.cue:46,55,60`) into one `let`.
8. Narrow the topology catch-all to `#Location` (AGENTS.md §10 phased) — only after measuring on `demo/topology-multicloud`.
9. Cap `--jobs`; measure the memory/wall crossover on the large cluster.
10. Shared compile (one process exporting many apps, or a persistent CUE server) — the only fix that attacks the dominant ~6 s per-child load within the CUE approach; largest effort, do last with 1–9 banked — and feed its outcome into the Phase 6 evaluation.

### Phase 4 — Defaults contract decision (blocker B2)

Decide and record: either `#AppIdentity.defaults` is **additive-only** (document it + a vet fixture asserting the conflict error is intended), or **nearest-wins** is wired via the bake on single-app renders (`#TakeDefaults` exists, unwired). Whichever way, add a golden test of the chosen per-key semantics. Write the decision as an AD. Do not start Phase 1 relocations before this is decided.

### Phase 5 — Documentation compression (pending user request)

Compress the user-facing prose so readers do not drown: README.md (841 lines) and AGENTS.md (784) get full compression passes — keep every rule and heading anchor, re-phrase long paragraphs into short technical English; CLAUDE.md becomes a thin file (its ASD-STE100 Requirements + a pointer to canonical AGENTS.md, killing the fork drift); GEMINI.md and `.agents/skills/*/SKILL.md` sharpened to current truth (the `mxc` skill still documents the pre-AD-030 layout). Apply the same standard to `docs/adapter-selection.md`, `docs/topology.md`, `docs/stack_library_spec.md`, `docs/oci-publishing.md`.

### Phase 6 — Adapter deprecation / replacement evaluation (research + decision; implementation is a later phase)

Adapters are the one place MXC still resembles a configuration management system, and the measured cost model shows CUE evaluation load (~6 s per process) is the dominant export cost. Before building further on the current projection adapters, evaluate whether they should be deprecated or replaced. **Search widely, compare honestly, decide, record.**

Minimum comparison set:
- **Current CUE adapters** — thin projection; measured costs and failure modes in `docs/EXPORT_PERFORMANCE.md` / `docs/ADAPTER_PERFORMANCE_TODO.md`.
- **timoni** — the existing proof of the "Go binary + CUE engine" hypothesis (CUE modules, OCI distribution, SSA apply): evaluate as the candidate replacement render engine before writing any custom Go adapter. See `docs/engine-comparison.md`. PoC A (2026-12-08): `file://` local modules are first-class (dev without a registry); rule — MXC emits the full image repository+tag+digest triple or leaves images to module defaults (tag-only overrides silently pair with the module's stale digest); `timoni mod vet` in CI; plane effort small, an MXC-canonical module family is the medium optional work. **The plane landed 2026-12-08** (`module/adapters/timoni/` + the `timoni?` engine block + `demo/cluster-flux` fixture, export- and `timoni bundle vet`-proven — see TODO §3.1 status); the disposition narrows to adoption + the optional module family.
- **KubeVela** — OAM app-delivery control plane; the strongest "MXC stays thin, the engine gains runtime" path, sharing the Crossplane slot (both are control planes MXC feeds, not becomes). See `docs/engine-comparison.md`.
- **Go binary adapters / native tool integrations** — projections as Go calling native CLIs/SDKs (flux CLI, helm SDK, kluctl render); removes CUE evaluation from the deploy path entirely, CUE stays the validation/parameters layer only. **Consider directly importing the cuex compiler library** (`kubevela/pkg/cue/cuex`, Apache-2.0): the provider-call convention (`#do`/`#provider`/`$params`/`$returns`) gives schema-checkable side-effect reads (NetBox, cluster state) with a battle-tested resolve-then-unify-back engine — Go layer only, `module/schema/` stays stock-cue, dependency version-pinned like any upstream. Framing: **cuex is the evaluator under the Go adapter, not the adapter itself** — projection logic stays CUE, evaluated in one persistent process (killing the ~6 s per-process load, the measured dominant cost); score this combination against the Phase-6 criteria, not cuex alone. PoC B (2026-12-08): the warm evaluator needs **plain cue-go only** (proven on a real MXC package — load once, then µs–ms per expression); cuex adds value only for provider side-effects, and that import carries a real budget — 398 modules, the kubevela/pkg replace block replicated by the consumer, cue pinned 0.14.1, ~12.6 ms per provider call (coarse-grained use only).
- **Crossplane-style composition** — how Crossplane solves "an application plus its adjacent resources" (XRs, Compositions, Claims); what an MXC→Crossplane projection would look like (MXC compiles parameters, Crossplane owns managed resources) and exactly where the responsibility line falls — checking which side of that line keeps MXC a parameters compiler rather than a CM system.
- **KRM pipeline / Cuestomize post-rendering** (already referenced in AGENTS.md as the policy-checking gold standard).
- **Native CRs where the engine already provides them** — Flux `HelmRelease`/`Kustomization` already are native inputs; measure how much of the kluctl adapter exists only for historical reasons.

Score every alternative against: (1) removes the per-process CUE load vs. the measured model; (2) keeps MXC a thin parameters compiler — **not** a CM system; (3) preserves the byte-stable value surfaces (a swap must not break consumers); (4) compatible with per-deployment schema pinning (Phase 2); (5) maintainable by an unfunded project; (6) keeps validation upstream-sourced (Phase 1 goal).

Deliverable: `docs/adapter-alternatives-evaluation.md` — comparison matrix + per-adapter recommendation (keep / deprecate / replace) — plus an AD recording the direction and, if replace, the migration path. Do not implement the replacement in this phase; but keep every Phase 1–3 change compatible with the leading candidate so nothing is built on soon-deprecated ground.

Remember the **data-plane direction** when evaluating: adapters (or other means) are not only deployment projection — they are also how compiled data flows into and out of systems that live behind a known API/schema. Roadmap cases: the CUE `#Network` definitions are NetBox IPAM data in minimalist form, with a future adapter exporting them back into NetBox (and NetBox usable as the source); derived artifacts such as **IP/port connection matrices** built from NetBox + application data, stored into Backstage or rendered as diagrams, or read back from Backstage via tooling. For the Go-side implementation of these flows, cuex is the natural engine (provider calls for NetBox/Backstage reads and writes; pure CUE schemas untouched) — as an optional online mode that never breaks offline-first compile. The chosen adapter direction must keep this class of integration possible.

### Findings coverage — every high-level problem maps to a work item

| Finding (docs/adapter-design-review.md) | Fixed by |
|---|---|
| 1 app-template schema fetched but unwired | 1.1 |
| 2 dead/misplaced kluctl `vars.yml` defaults | 1.4 |
| 3 pvc.yaml Jinja storage-class default | 1.4 |
| 4 hardcoded kubectl image | 1.4 |
| 5 triplicated app-template pin | 1.5 |
| **6 O(N²) owner-election pattern — cost claim corrected, still to be fixed** | **3.5** |
| 7 redundant CUE evaluations per command | 3.1–3.4 |
| 8 topology `#Cluster|#Location` disjunction catch-all | 3.8 |
| 9 per-app re-merge + double CRD walk | 3.6 |
| 10 defaults merge semantics (blocker B2) | Phase 4 |
| 11 HelmRepository hardcoded + unvalidated | 1.2 |
| 12 Flux Kustomizations hand-built | 1.2 |
| 13 external/ trust boundary | 1.3 |
| 14 adapter fallback literals below the defaults layer | 1.6 |
| 15 jq split fragility + APP_INDEX_EXPR duplication | 3.2 |
| 16 cluster-standalone legacy traversal | 1.7 |
| 17 merge-machinery waste (dup keys, triple read) | 3.7 |
| 18 `schema.bkp/` duplicate tree | 1.3 |
| 19 `zzprobe` in the publishable module | 1.3 |
| 20 CI runs a 7-check subset, not the suite | 0.1 + 0.3 |
| 21 AGENTS.md command drift | 0.2 |
| Blockers B1 / B2 / B3 / B4 | Phase 0 / Phase 4 / Hard rules / Hard rules |
| NEW: APP_INDEX_EXPR semantic drift (comparison C2b) | 3.2 |
| NEW: adapters-as-CM-system smell + ~6 s CUE load | Phase 6 |

`docs/ADAPTER_PERFORMANCE_TODO.md` open work → coverage: per-app full package load (~6 s) → 3.10 **and** Phase 6; `--chunk` ETA + render timeout → 0.4; pathological-pattern guard → 0.4; render-time regression test → 0.3; aggregator ordering stays recipe-side → Hard rules (documented constraint, EXPORT_PERFORMANCE §5.4).

## Acceptance criteria (test definitions — Phase 0.3 defines the gates that enforce them)

- The `#App` key audit table exists; every key maps to an upstream schema (with version) or a documented MXC policy field; `cue vet` catches a deliberate typo in every domain (app-template values, Flux HelmRelease/HelmRepository/Kustomization, kluctl helmChart, kustomize).
- Schema pinning works end-to-end: the two-cluster demo pins different fluxcd schema versions and both compile; online mode resolves an un-vendored ref; offline CI stays green with no egress.
- CI runs `mxc::test::all`; snapshot, golden, drift, and benchmark gates all land; before/after numbers for every Phase 3 item are appended to `docs/EXPORT_PERFORMANCE.md`.
- A single-app export issues ≤2 CUE processes; the kluctl plane renders its projection exactly once.
- No engine default is typed into a schema block; no output key changed without an alias window; every relocation has its alias in place for one release.
- All commands documented in AGENTS.md resolve; the checklist gates pass.
- Phase 6 lands `docs/adapter-alternatives-evaluation.md` and the direction AD — every adapter has an explicit keep/deprecate/replace recommendation.

## Deliverables

1. Code + tests + gates (Phases 0–4), each phase a separate reviewable PR.
2. `docs/EXPORT_PERFORMANCE.md` — updated measurements per change.
3. `docs/adapter-design-review.md` — findings marked fixed/deferred as you go.
4. The `#App` key audit table (`docs/app-key-audit.md`).
5. Three new Architecture Decisions: (a) schema versioning & per-deployment pinning, (b) the defaults-contract decision (Phase 4), (c) the adapter direction decision (Phase 6).
6. `docs/adapter-alternatives-evaluation.md` — the Phase 6 comparison matrix and per-adapter recommendation.
7. CHANGELOG entries per release.

## Out of scope (explicitly)

- **Implementing** an adapter replacement — Phase 6 produces the evaluation, the per-adapter recommendation, and the AD; implementation is a separately scheduled phase. Until then keep the value-surface inventory byte-stable (vars.yml contract keys, `helmChart` output key, `kustomize_overlays` wire name, jq split, "adapter vars first / projection wins") so a later swap stays possible.
- Changing the `mxc-library` repository's public shape beyond what alias windows require.
- The vendored `cue.mod/pkg` copies under `demo/` — read-only inputs.
