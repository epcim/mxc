# Adapter Layer Design Review — Defaults Ownership, Merge Performance, Relocation Readiness

*Date: 2026-12 · Method: 3 parallel read-only reviewer subagents (design/correctness, performance, compatibility/test-gaps) + parent-side verification of every high-impact claim. No files were modified by reviewers. The fix pass is deferred by design ("ask the more intelligent model later").*

## Thesis verdict

**The design flaw holds in substance, with one important correction.**

- **Refuted — the literal Flux HelmRelease example.** The vendored Flux CRD schema (`module/schema/external/flux/v2/helmrelease.v1.7.1.cue`) is types-only *by upstream design*: the Flux CRD publishes no JSON-schema defaults (`interval` is required upstream; defaults live in controller code). The adapter's `#HelmReleaseDefaults` (`module/adapters/flux/defaults.cue:41-47`, verified) is **documented, intentional MXC policy** — the concrete tail of the AD-030 merge chain (app > cluster > adapter tail), overridable at both levels. Moving it "upstream" is impossible (nothing to move); typing it into the schema block reintroduces the documented AD-031 per-app re-walk/OOM trap. **This placement is correct.**
- **Confirmed — where it really hurts:**
  1. **app-template**: the pinned upstream `values.schema.json` *with default values* is fetched, committed (`schema/fetched/app-template.app-template-4.6.2.json`) and catalog-pinned (`schema/catalog.cue:49-54`) — but has **no `cue:` conversion block**, so it is never converted, never synced, never referenced. The adapter hand-builds the whole values tree unvalidated (`helm/app-template/projection.cue:34-115`). The exact thesis pattern in its strongest form. *(Verified: entry lacks `cue:` block.)*
  2. **kluctl Jinja plane**: environment-specific defaults (`longhorn`, `Europe/Prague`, `kubectl:1.31.0`, chart pins) live in adapter YAML/Jinja, outside CUE validation and outside the defaults layer — including ~140 lines of **dead** `template:`/`flavors:` blocks shipped into every generated project. *(Verified: Jinja templates consume only `helmChart`/`context`/`kustomize`/`patched`; zero consumers for `template.*`/`flavors.*`.)*
  3. **Trust boundary**: hand-written unpinned "upstream-shaped" types sit beside catalog-pinned generated types in `module/schema/external/` with no per-file disclosure.
- **Emerging rule** (what MXC should enforce): *structure and validation come from upstream schemas; defaults live in the schema/defaults layer as **concrete tail constants** (MXC policy, AD-030 chain); adapters are thin projections.* The app-template case is the flagship violation.

## Findings (severity-ordered, one per line)

### P1 — Design-flaw core (defaults living in adapters)

1. `schema/catalog.cue:49-54` + `module/adapters/helm/app-template/projection.cue:34-115` — pinned upstream app-template values schema never converted/referenced; adapter hand-builds the values tree unvalidated — wire the `cue:` catalog block, run schema convert/sync, unify `#Projection.output` with the generated type.
2. `module/adapters/kluctl/vars.yml:1-66` (copied into every generated project by `mxc-kluctl-plane.just:120-123`, loaded first at `:125`) — adapter-owned default store: `template.contracts` hardcodes `longhorn`/`local-path` (domain of `defaults.k8s.storage`), `TZ: Europe/Prague` ×2 (dup of `#DefaultsMxcLab.env.TZ`), chart pins `1.3.2`/`4.6.2` (2nd/3rd copy of `#DefaultChart`), per-app `flavors` incl. `adguard`/`octoprint`/`netbird-gw` (belong in stack `_flavor` maps, AGENTS.md §8); **`template.*`/`flavors.*` are dead** (verified) — delete dead blocks; migrate live entries domain-by-domain into the defaults layer with `adapter/vars.yml` as the alias window.
3. `module/adapters/kluctl/overlays/pvc.yaml:13-15` — Jinja defaults `storageClassName: longhorn` (+ `1Gi`, `ReadWriteOnce`) invent environment-specific values in the publishable adapter; invisible to `cue vet`; non-Longhorn clusters silently bind PVCs to a nonexistent class — resolve class from `defaults.k8s.storage.defaultClass` in CUE at export; delete the Jinja defaults.
4. `module/adapters/kluctl/overlays/rollout-restart.yaml:75` — hardcoded `bitnami/kubectl:1.31.0`, not overridable, drifts from cluster k8s version — make it a `restart.kubectlImage` field with a defaults-layer default.
5. Triplicated app-template pin — `helm/app-template/fixtures.cue:12` (`*"4.6.2"`), `argocd/projection.cue:46-47` (literal `"4.6.2"`), `kluctl/vars.yml:68` — violates "Derive, Don't Duplicate"; no drift detection — one shared `#DefaultChart` in the schema/defaults layer + a drift gate.

### P1 — Performance (the reported "adapters combine deployments" impact)

6. `module/adapters/flux/projection.cue:481-489,495-503` — O(N²) owner-election comprehensions (`_nsFileOwner`/`_repoFileOwner`) force every other app's adapter-output evaluation per app, on every full-plane export (verified pattern) — move owner election into the export recipe (one jq/sort pass over rendered JSON, O(N log N)), or at minimum key the inner scan on the materialized `"<ns>/<app>"` prefix.
7. `module/mxc.just`, `module/mxc-cue.just`, `module/mxc-fluxcd.just`, `module/mxc-kluctl-plane.just` — 3–6 full-graph CUE evaluations per lifecycle command (single-app export: 4; `--chunk`: ~4N; flux apply: 6; kluctl export renders the same expression twice); each process re-parses the vendored module incl. the ~880-line HelmRelease CRD — thread index results through, skip the redundant probe/`SEL_OF`, reuse `_app-ns` from `_app-resolve`, render once to JSON and derive `vars.yml` via `yq -P`.
8. `module/schema/mxc/topology.cue:40-44` — catch-all `[=~"^[a-zA-Z0-9_-]+$"…]: #Cluster | #Location` disjunction on every named child; both open branches carried recursively (verified) — narrow the catch-all to `#Location` (clusters under `clusters:`), phased per AGENTS.md §10.
9. `module/adapters/flux/projection.cue:84-94` (+ `module/schema/merge.cue:64-129`) — per-app re-merge of the identical cluster-level tail via `#MergeDomain` (4-level comprehension, `list.Contains` re-tested per level), and the vendored CRD walked twice per charted app (model typing `app.cue:86` + projection `:218`) — extend the AD-031 R2 bake to pre-merge cluster+defaults into one injected literal; per-app merge collapses to 2-element nearest-wins.

### P2 — Correctness / contract

10. `module/schema/adapter.cue:74-80` — app-over-cluster defaults merge on the adapter path is native unification (intersect-or-error), **not** the documented AD-030 "app wins"; once the fold concretizes cluster values, a differing app scalar fails export with a conflict; `#TakeDefaults` (nearest-wins) exists but is deliberately unwired (`merge.cue:120-125`) — either document `defaults` as additive-only (+ vet fixture asserting the intended conflict) or fold app defaults via the bake on single-app renders.
11. `module/adapters/flux/projection.cue:194` (+ `:187-197`) — HelmRepository `interval: "1h"` hardcoded, no policy block, no vendored HelmRepository schema (whole doc unvalidated) — add a `flux.helmRepository` policy block + catalog entry.
12. `module/adapters/flux/projection.cue:299-325,362-421` — Flux Kustomization CR + both payload kustomizations hand-built, no unification with vendored `kustomize/v1beta1`/Flux schemas (only HelmRelease is checked) — unify with `kz.#KustomizationUpstream`; add the kustomize-controller CRD to the catalog.
13. `module/schema/external/` — hand-written unpinned approximations beside pinned generated types: `kluctl.cue:5-13` (`#HelmChartSpec` with embedded defaults `skipCRDs *false`, `skipPrePull *true`), `argocd.cue:47-52` (lossy `#Application`), `netbird.cue` (outside the catalog despite a pinned fetch existing) — vendor the real kluctl HelmChart spec + netbird via the catalog; stamp hand-written files with a "hand-written approximation — not vendored" header.
14. `module/adapters/helm/app-template/projection.cue:21,24,60` — fallback literals `cluster.local`/`traefik`/`TCP` below the defaults layer; `TCP` duplicates the `#PortSpec` default (`external/imports.cue:23`) — hoist to shared constants in the schema layer.
15. `module/mxc-kluctl-plane.just:149` (+ `APP_INDEX_EXPR` duplicated in `module/mxc.just` and `module/mxc-kluctl-plane.just` — verified present in both) — helm-vs-chartless split decided by `jq '.apps[$a].helmChart.chartName'` over projection JSON: any relocation changing the `helmChart` output key flips every generated deployment's adapter variant — relocation must preserve output key shapes byte-stably; dedupe `APP_INDEX_EXPR` to one file; add a split gate.
16. `demo/cluster-standalone/deployment.yml:2-18` — legacy hand-export consumer with `../../module` parent traversal (violates the self-contained OCI rule, AGENTS.md §10), rendered by no CI gate — regenerate via the kluctl-plane export or delete.
17. `module/schema/merge.cue:73` (+ `module/adapters/kluctl/projection.cue:46,55,60`) — `_keys` comprehension carries per-level duplicates (merge body re-runs per occurrence); kluctl re-does the `kustomize` presence read 3× per app — dedupe keys (`list.Unique`); hoist to one `let`.

### P3 — Hygiene (both verified)

18. `schema.bkp/` — full duplicate of the schema tool directory; two committed copies of upstream artifacts drift and blur provenance — delete or gitignore.
19. `module/zzprobe/p.cue` — scratch probe inside the publishable module (ships with the OCI package) — remove or move under `.config/`.

### Test & CI gaps

20. **CI entry is a narrow subset** (verified via dry-run): `.woodpecker.yml` runs `just -f mxc.just test`, a hand-rolled 7-check recipe (module/schema vet, root `test/*.cue` vet, topology + bind fixtures). It never touches `module/test/` (secrets projections + negative fixtures — the latter need an expect-fail runner that does not exist), `demo/cluster-flux/check.cue`, `demo/chart-boilerplate`, `pkgsplit`, or `cluster-standalone` (all 0 matches in the CI dry-run). No adapter-output snapshot test (`demo/cluster-flux/.mxc/flux/apps/**` is committed but never re-exported/diffed), no golden `vars.yml` comparison, no default-drift gate for the triplicated pin. `mxc::test::all` exists (verified) and is the documented full suite — CI should invoke it (or `test` should forward to it).
21. **AGENTS.md command drift** (verified): `mxc::validate`, `mxc::build`, `mxc::diff`, `mxc::run`, `mxc::apply` do not resolve in any mount of this checkout (root `Justfile`, `-f mxc.just`, parent dir), yet the Key Commands section and the Verification Checklist ("Ensure `just mxc::validate` … exit code 0") instruct every agent to run them — agents following AGENTS.md literally cannot pass their own checklist. Re-point AGENTS.md at the real recipes (`mxc::test::all`, `mxc::test::alpha`, `mxc::flux::*`, `mxc::kluctl::*`) or restore the recipes.

## Refuted / downgraded reviewer claims

- **"CI runs a nonexistent recipe; the entire suite is skipped"** — REFUTED. `just -f mxc.just test` exists (import chain: `mxc.just` → `import 'module/mxc.just'`) and expands into 7 real checks (verified by dry-run). Downgraded to finding 20: the CI entry is a *narrower* gate than the documented suite, so the practical exposure (adapter-default drift unobserved by CI) survives via a different mechanism.
- **"Flux HelmRelease defaults belong in the upstream schema"** — REFUTED for Flux specifically (see thesis verdict): upstream publishes no defaults; the adapter's concrete tail constant is the documented, correct design.

## Blockers

**Nothing ships in this pass** (review-only; docs changes only). For the future defaults-relocation / adapter re-evaluation, the blockers are:

- **B1 — CI coverage first (finding 20):** point CI at `mxc::test::all`, wire the cluster-flux/module-test gates, add snapshot + drift tests. Until then, any relocation ships unobserved.
- **B2 — Decide the defaults contract (finding 10):** "defaults come from the schema layer" is incoherent while app-over-cluster merge is intersect-or-error on the adapter path. Either document additive-only (with a fixture) or wire nearest-wins via the bake.
- **B3 — Engine defaults stay concrete tail constants:** typing them into schema blocks reintroduces the AD-031 per-app re-walk/OOM trap and concrete-unification conflicts. Relocation moves *files/ownership*, not *typing*.
- **B4 — Output key shapes stay byte-stable (finding 15):** the real consumers are non-CUE (Jinja templates, `jq` in the kluctl plane, committed `.mxc/flux` output, generated `deployment.yml`).

The **CUE-adapter → Go-binary re-evaluation** is not blocked by findings — it is a direction decision. The value surfaces a Go/native integration must reproduce are inventoried: the `vars.yml` contract keys (`template.contracts.*`, `flavors.*`), the `helmChart` output key, the `kustomize_overlays` wire name (AD-048 pending), the jq helm/chartless split, and the "adapter vars first / projection wins" two-layer merge (`mxc-kluctl-plane.just:123-128`).

## Corrections (post-comparison, 2026-12-07)

A second read-only reviewer pass — now persisted at [docs/perf-design-comparison.md](perf-design-comparison.md) — settled the open conflicts against the code:

- **Finding 6 — mechanism corrected.** The quadratic owner-election comprehensions exist, but they do **not** force other apps' adapter evaluations: `_apps` is built under the selector guard *before* `#AppAdapter` instantiation (`flux/projection.cue:463`), and on full exports every app's output is evaluated anyway (it is the export itself). The O(N²) term is field reads over already-required values — sub-second at N≈40. Move owner election into the recipe for **simplification and parallel safety, not speed**, and only under the three safety conditions listed in the comparison (app-independent content, atomic tmp+`mv` promote, byte-identical lexicographic tie-break).
- **Finding 7 — refined.** "3–6 evaluations per command" and EXPORT_PERFORMANCE's "4 CUE processes per chunked child" are the same fact at different scopes (the extra counts are flux apply/status index pairs and the kluctl double render). The only full-plane redundancy in the recipes is the kluctl plane rendering the same expression twice.
- **New hazard (found by the comparison):** `APP_INDEX_EXPR` has already drifted semantically between `module/mxc.just` and `module/mxc-kluctl-plane.just` — the kluctl copy's flux predicate adds a `#app-template` fallback the other lacks — a live misrouting hazard. Deduping the expression is prerequisite work for everything that trusts the index.
- **Findings 8 and 9 validated as real costs:** finding 9 is on the measured hot path (marginal ~0.5 s/app term); finding 8 is topology-only and unmeasured — measure on `demo/topology-multicloud` before acting.

## Highest-leverage first moves (for the fix session)

1. Wire the app-template schema pipeline: `cue:` catalog block → convert/sync → unify `#Projection.output` with the generated type (deletes the largest body of hand-built structure; collapses the pin triplication).
2. Delete the dead `template:`/`flavors:` blocks in `module/adapters/kluctl/vars.yml`.
3. Move Flux owner election out of CUE into the export recipe; collapse the redundant `cue` processes per lifecycle command.
4. Point CI at `mxc::test::all`; fix AGENTS.md command drift.
5. Only then: relocate remaining adapter defaults domain-by-domain with alias windows (per the phased-deprecation pattern).

## Related

- [docs/perf-design-comparison.md](perf-design-comparison.md) — settles this review's performance conflicts (finding 6/7 corrections) and supplies the 12-item improvement plan.
- [docs/engine-comparison.md](engine-comparison.md) — extends this review's adapter direction into the timoni/KubeVela/K0rdent evaluation (Phase 6 material).
- [docs/fix-phase-prompt.md](fix-phase-prompt.md) — the remediation handoff built from this review.
