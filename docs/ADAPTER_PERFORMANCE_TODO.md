# Adapter performance — TODO and findings

Status: open. This file collects everything we know about why adapter rendering is
slow, where it overflows, and what has been measured. It exists so the next change
does not rediscover it — twice now a small model edit turned a 40-second export into
a hang or a crash.

## How the export is executed

`just mxc::export` → `mxc::cue::render` → a **generated overlay** `zz_<plane>.<pid>.cue`
that imports the plane package, binds `#Bind` to the cluster, exports
`adapters.<plane>.output.apps`, then deletes itself.

The overlay exists because of AD-029: a committed top-level `adapters:` binding is
evaluated by *every* `cue` invocation, not lazily. With such a binding committed, even
`cue export -e cluster.clusterName` cost ~10 s and ~900 MB on a 30-app cluster, because
the bind walks the entire app inventory.

`--chunk` (AD-033) exports one app per invocation to bound memory; `--force` bypasses
the source-stamp cache.

## Measurements

| Scenario | Apps | Time | Notes |
|---|---|---|---|
| `cue export -e cluster.clusterName`, committed adapter binding | 30 | ~10 s / ~900 MB | the case AD-029 removed |
| Index query (`APP_INDEX_EXPR`) | 37 | 0.59 s | |
| Single-app render | 37 | ~6.3 s | almost all of it is CUE package load, not the app |
| Full export | 37 | ~24 s | measured 2026-11 on cluster-home |
| Full export, `--chunk` | 41 | 1–3 min | bounded memory, process per app |

## Failure modes seen in practice

### 1. Cycle when building one app's `files` from every app

The bootstrap-stage aggregator originally enumerated all apps while building one app's
`files`. CUE reported `cyclic reference to field ".mxc/flux/bootstrap/kustomization.yaml"`.
Fix: the adapter never enumerates `_apps` inside a `files` block; the export recipe
writes the aggregator from the files on disk, after the write loop.

### 2. Self-reference inside a mixin — stack overflow

A deploy-gate field was defined as `flux: gate: enabled: *true | bool` and read back via
`let _gated = flux.gate.enabled` in the same mixin. Evaluation recursed:
`fatal error: stack overflow` (`runtime: goroutine stack exceeds 1000000000-byte limit`),
with the export stuck at `[1/41]` forever.
Fix: the switch became a **package-level** field (`gateEnabled`), read once and never
from inside the structure that defines it. An app-level field was not an option: the
`#App` schema is closed.

### 3. Unifying the cluster facet inside per-app work

A mixin used `(cluster & {gate: {enabled: *true | bool}}).gate.enabled`. That unifies
(and can force) the whole cluster structure once per app instance. The first attempt
stalled the export at app 1 of 41; the AD-029 note predicted exactly this class of
problem.
Rule: per-app code reads only the narrow facet it was handed (`S.cluster.*`), never
`cluster` itself.

### 4. Optional-field reads that force evaluation

`(S.spec.flux.helmRelease.dependsOn // [])`-style defaults pull the whole block. The
working idiom in this repo is the presence test `spec.flux != _|_` plus a soft default
in the schema (`*false | bool`), read with the pre-unified shape
`(S.spec & {flux: {installStage: *false | bool}}).flux.installStage`.

## Open work

- [ ] **Per-app export still pays full package load (~6 s).** Nothing in an app render
      needs the other apps, yet CUE parses and loads every package under `cue.mod/pkg`.
      Investigate: a smaller evaluation root per app, or caching the compiled instance
      across a chunked run (`--chunk` currently spawns N processes).
- [ ] **`--chunk` has no progress ETA.** A 41-app run prints `[n/41]` but no timing, so
      a stall looks like slowness. Add elapsed/estimate output.
- [ ] **No guard against pathological patterns.** A `cue export` timeout in the render
      recipe would turn a hang into an error naming the expression and the app. Add a
      wall-clock cap with a diagnostic message.
- [ ] **No regression test for render time.** A tiny benchmark (index query + one app +
      full export on the demo cluster) run before merge would have caught both the
      stack overflow and the cluster-unification stall.
- [ ] **Aggregator ordering is recipe-side.** The apps aggregator and the bootstrap
      aggregator are written by shell in `mxc.just`. Moving them into the adapter is
      blocked by failure mode 1; document the constraint where the recipe lives.

## Rules for future adapter work

1. Never enumerate the app inventory while building one app's files (failure 1).
2. Never read a field back out of the structure that defines it (failure 2).
3. Never unify `cluster` inside per-app code — use the facet (failure 3).
4. Prefer presence tests and soft defaults over `//` fallbacks that force a block.
5. If a change makes an export slower or hang, stop and measure before adding more:
   `time cue export -e gateEnabled`, `time just mxc::export <one-app>`, then
   `--chunk` on the real cluster model.
