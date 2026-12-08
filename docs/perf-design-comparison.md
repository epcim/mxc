
# Performance-docs vs design-review comparison (code-grounded)

*Related: [docs/fix-phase-prompt.md](fix-phase-prompt.md) — the remediation handoff this comparison feeds; [docs/adapter-design-review.md](adapter-design-review.md) — the original findings it corrects; [docs/engine-comparison.md](engine-comparison.md) — the engine direction (Phase 6).*

Scope: `docs/EXPORT_PERFORMANCE.md` (rev 03c8aba), `docs/ADAPTER_PERFORMANCE_TODO.md`, `docs/adapter-design-review.md` vs `module/adapters/flux/projection.cue`, `module/adapters/kluctl/projection.cue`, `module/schema/merge.cue`, `module/schema/mxc/topology.cue`, `module/mxc.just`, `module/mxc-cue.just`, `module/mxc-kluctl-plane.just`. Read-only; nothing edited.

## (a) Agreement matrix

| Claim | Both docs agree | Code evidence |
|---|---|---|
| Per-child fixed load dominates (~6 s); marginal per-app cost is small | EXPORT_PERFORMANCE §1/§5.5 = ADAPTER_PERFORMANCE_TODO "open work" #1 | one-app render 6.3 s vs full 24 s |
| Redundant CUE processes per lifecycle command | EXPORT_PERFORMANCE §5.2 = design-review finding 7 | `mxc.just:151,467,566` (three `APP_INDEX_EXPR` renders per single-app export), plus `_app-ns` (`mxc.just:128`) re-asks the same index |
| No shared compile / no build cache | EXPORT_PERFORMANCE §5.1 = design-review finding 7 ("each process re-parses the vendored module incl. the ~880-line HelmRelease CRD") | verified `module/schema/external/flux/v2/helmrelease.v1.7.1.cue` (~880 lines), loaded per child |
| Aggregators must stay recipe-side (cycle) | EXPORT_PERFORMANCE §5.4 = TODO failure 1 = design-review finding 6's proposed direction | cycle rule enforced by comment at `flux/projection.cue:~478-480` and the recipe writers in `mxc.just:598-640` |
| First move = eliminate redundant evaluations, not re-architect | §5.2 fix ("parent holds the index already") = finding 7's "thread index results through, skip the redundant probe/SEL_OF" | see (e) |

## (b) Conflicts, settled against code

**C1 — Owner-election O(N²) (design-review #6) vs "`--sel` leaves other apps unforced" (EXPORT_PERFORMANCE §5.5). Verdict: EXPORT_PERFORMANCE is right; finding 6's mechanism is wrong on both paths.**

- `_apps` is built under the guard `if _filter == "" || _filter == appKey || _filter == "\(catKey)/\(appKey)"` (`flux/projection.cue:463`), *before* `#AppAdapter` is instantiated (lines 461-472). Under `--sel`, other apps' `#AppAdapter` never exists, so `_nsFileOwner` (481-489) / `_repoFileOwner` (495-503) iterate a one-element map. Empirical proof: a one-app render costs 6.3 s ≈ the load floor; if owner election forced 37 adapter evaluations it would cost ≈ the full 24 s. It does not.
- On the full export (`_filter == ""`), every app's adapter output is evaluated **anyway** — it *is* the export output (`apps: {for k, a in _apps …}`, line ~510). The owner comprehensions add O(N²) traversals of *already-required* values (`a2.namespace`; repo: N² × per-decl `d2.metadata.name` reads), i.e. field reads, not N adapter evaluations. At N≈40 this is sub-second against ~24 s.
- So: finding 6's *pattern* observation is correct (there is a quadratic comprehension), its *cost claim* ("force every other app's adapter-output evaluation per app, on every full-plane export") is refuted by both the code structure and the measured model. EXPORT_PERFORMANCE §5.5 holds for the `--sel` path it describes.

**C2 — "3-6 full-graph evaluations per lifecycle command" (finding 7) vs "4 CUE processes per chunked child" (§1). Verdict: same fact, different scopes; both correct.** The four processes (§1: `_app-resolve`, plane probe, render, `SEL_OF` — `mxc.just:151/467/566` + render) are the single-app/chunk case. The design review additionally counts: flux apply/status — `_app-resolve` + `_app-ns` pairs at `mxc-fluxcd.just:117, 293-295, 391-394` (≥5 index queries ≈ its "6"); kluctl export — the **same projection rendered twice** (`mxc-kluctl-plane.just:38-44`, yaml then json) plus an index query (`:77`). No conflict; the docs are complementary, and the kluctl double-render is the only place where the extra evaluation is a *full-plane render*, not a 0.59 s index query.

**C2b — bonus finding (drift already happened):** `mxc-kluctl-plane.just:15` claims its `APP_INDEX_EXPR` is "byte-identical with mxc.just" — it is not: the kluctl copy's `flux:` predicate adds the `#app-template` fallback that `mxc.just:22` lacks. Design-review finding 15 ("duplicated … verified present in both") is confirmed *and already semantically drifted*. This is a correctness hazard, not just perf.

## (c) Gaps in EXPORT_PERFORMANCE's open-bottleneck list

- **Finding 9 belongs on the list — it is on the measured hot path.** Verified: per-app 3-map `#MergeDomain` over an identical cluster tail (`flux/projection.cue:84-94`), and the vendored HelmRelease CRD unified twice per charted app (model typing `module/schema/mxc/app.cue:86` + projection `flux/projection.cue:218`; a third one-time site is `mxc/defaults.cue:81`). Frame: it is a **marginal-cost** item (~0.5 s/app implied by 24 s − ~6 s load over 37 apps), not a fixed-load item — fixing it shaves an estimated single-digit seconds off a full export and ~nothing off a chunked run (load-bound). Add as bottleneck 7.
- **Finding 8 belongs on the list only as a topology-path item.** Verified: catch-all `[=~"^[a-zA-Z0-9_-]+$" …]: #Cluster | #Location` at `module/schema/mxc/topology.cue:40-44`, both branches open (`…`) and `#Location` recursive, so every named child carries a two-branch disjunction recursively. But the measured cluster-home is a standalone `#Cluster` (AGENTS §"Migration"), so the 6.3 s / 24 s numbers **do not include this cost**. Add it with an "unmeasured, topology-only; measure on `demo/topology-multicloud` first" caveat rather than with a magnitude.

## (d) Prioritized future-improvement plan (smallest fix first; impact in the measured model)

1. **Thread the index through the chunk child** (`mxc.just:441` parent already holds it; drop the child's `_app-resolve`/probe/`SEL_OF` at `:151/467/566`). Smallest fix, pure recipe. Saves ~3 × 0.59 s ≈ 1.8 s of the ~8 s child → ≈ 12 s of the 45 s `--jobs 6` run.
2. **Dedupe `APP_INDEX_EXPR` and fix the kluctl drift** (`mxc-kluctl-plane.just:15` vs `mxc.just:22`). Zero perf gain, removes a live misrouting hazard (C2b); prerequisite for everything else that trusts the index.
3. **Kluctl plane: render once to JSON, derive `vars.yml` with `yq -P`** (`mxc-kluctl-plane.just:38-44`). Saves one full-plane render (the largest single redundancy anywhere in the recipes).
4. **Flux apply/status: reuse `_app-ns` from `_app-resolve`** (`mxc-fluxcd.just:293-295, 391-394`). Saves 0.59 s per call site; trivial.
5. **ETA + wall-clock render timeout** (§5.3 / TODO open work). No time saved; converts hangs into named errors — do before any structural change so regressions are observable.
6. **Render-time regression benchmark** (TODO open work; demo cluster: gate expression + one app + full export). Gate for items 7-9.
7. **Move Flux owner election into the recipe** (finding 6, reframed per C1): expected CUE saving is small (sub-second at N≈40), so do it for *simplification and parallel safety*, not speed — conditions in (e) below. Keep the lexicographic tie-break byte-identical (B4).
8. **Extend the AD-031 R2 bake to pre-merge cluster tail + adapter tail for `flux.helmRelease`** (finding 9): the bake machinery already exists (`mxc-cue.just` `--chain` / `_bakedDefaults`); collapse the per-app merge to 2 maps. Targets the ~0.5 s/app marginal term.
9. **Single CRD typing site** (finding 9b): keep the projection-side check (`flux/projection.cue:218`), drop one of the model-side walks per merge.cue rule 2 ("data in, data out"). Shares item 8's savings.
10. **Narrow the topology catch-all to `#Location`** (finding 8), phased per AGENTS §10 — only after measuring on `demo/topology-multicloud`.
11. **Cap `--jobs` and measure the memory/wall crossover** (§5.6); cheap guard.
12. **Shared compile** (§5.1: one process exporting many apps, or a persistent CUE server) — the only fix that attacks the dominant 6 s per-child load; largest effort, do last with items 1-9 banked.

## (e) What the perf docs know and the design review missed entirely

The design review never considers the **`--jobs` parallel path or its serialization hazards** — the shared-name overlay unification (§3.1), the in-place aggregator rewrites fixed with tmp+`mv` (§3.2), and the §3.3 one-directory rule — nor the **stamp cache** (full-export purity check, explicitly disabled for `--chunk`, `mxc.just:~425`) or the **measurement protocol** (`gateEnabled` as the load floor). That omission matters for its own proposal: moving owner election into the recipe is only safe while (i) ns/helmrepo file content stays app-independent — true today (`interval: "1h"` is a constant, `flux/projection.cue:194`), (ii) every writer of a shared file promotes atomically (extend §3.2's tmp+`mv` to ns/repo files, since chunked children in one namespace would then race on `namespaces.yaml`), and (iii) the full-export recipe election reproduces today's lexicographic owner deterministically (byte-stable output, design-review B4). The perf docs also supply the load-bound diagnosis that reframes several design-review perf findings: with ~6 s fixed load per process and ~0.5 s marginal per app, redundancy elimination (process counts) is the cheap win and only a shared compile moves the floor.