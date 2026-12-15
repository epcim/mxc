# Export performance

Scope: what one `mxc::export` invocation pays, how the three execution paths differ,
which serialization hazards the parallel path had, and how to measure a change.

This document records measurements only. The failure catalogue and the rules for
adapter work are in [ADAPTER_PERFORMANCE_TODO.md](ADAPTER_PERFORMANCE_TODO.md) — read
that file before you change the projection.

Last measured revision: `03c8aba` (2026-12-07), cluster-home, 37–41 apps.

Legend: **M** = measured, **E** = estimated from the measured parts.

## 1. Cost model

One `cue` process pays a large fixed cost before it evaluates anything of the model.
The fixed cost is the parse and unify of the cluster package plus the vendored module
closure under `cue.mod/pkg`. The marginal cost of one app is small against it.

| Cost item | Value | Class | Source |
|---|---|---|---|
| `cue` start + package load + unify, any invocation, 7-app flux cluster | ~1.8 s | M | AD-033 (2026-11-16) |
| marginal evaluation of one app, same run | ~0.7 s | M | AD-033 |
| one-app render, 37-app cluster | 6.3 s (nearly all of it is load) | M | AD-046 |
| app index query (`APP_INDEX_EXPR`, 37 apps) | 0.59 s | M | AD-046 |
| full export, one process, 37 apps | ~24 s | M | AD-046 |
| `cue export -e cluster.clusterName` with a committed top-level adapter binding, 30 apps | ~10 s / ~900 MB | M | AD-029 |
| full `--chunk`, serial, 41 apps | 1–3 min | M | export benchmark 2026-11 |
| full `--chunk --jobs 6`, 41 apps | ~45 s | E | commit `03c8aba` |

The fixed cost is not constant. It grows with the cluster model and with the vendor
closure. Treat ~1.8 s as the floor of a small cluster and ~6 s as the cost on the
large one.

### What one chunked child actually pays

A child is `just -q mxc::export <category>/<appKey> --adapters flux -d <cluster>`.
The recipe issues four CUE processes for one app:

| Step | CUE processes | Note |
|---|---|---|
| `mxc::_app-resolve` | 1 index query | resolves `category/appKey` to appKey + appName |
| plane probe | 1 index query | confirms the app has flux output |
| `mxc::cue::render` | 1 render | whole projection under `appFilter` (bottleneck 5) |
| `SEL_OF` status lookup | 1 index query | prints the ✓ line as `category/appKey` |
| write loop | 0 | `jq` per app, one `yq` per document |

Per-child total ≈ 3 × 0.59 s + 6.3 s ≈ 8 s (**E**, from the measured parts).
The three index queries ask the same question three times (bottleneck 2).

## 2. Execution paths

| Path | Processes | Peak memory | Wall time (37–41 apps) | Optimises |
|---|---|---|---|---|
| default (`mxc::export`, no `--chunk`) | 1 | whole app map — **7.25 GiB at 37 apps** (M, 2026-12-14) | ~24 s (M) | wall time |
| `--chunk` (`--jobs 1`) | 1 per app, serial | one app | 1–3 min (M) | peak memory (AD-033) |
| `--chunk --jobs 6` (default width) | up to 6 | 6 × one app — **3.36 GiB, 209 s** (M, 2026-12-14) | ~45 s (E, faster hosts) | wall time at bounded memory |
| `--chunk --jobs N` | up to N | N × one app | ≈ per-child total × apps / N while the run is load-bound (E) | wall time at the memory you accept |

Notes:

- `--jobs` applies to the flux plane only. The chunk list comes from the model index
  filtered to `.flux == true`, so kluctl-bound apps stay out: the strict per-app
  selector rejects them.
- The kluctl plane exports a whole project in one process. `--chunk` does not apply.
- The source-stamp cache does not apply to `--chunk`. A chunked run always executes.
- No path is memory-free. The single-process path holds every app at once; AD-029
  showed that one eager binding of the adapter at top level cost ~900 MB on 30 apps.
- **Measured peak, 2026-12-14 (8 GB host, 37 apps, model `mxc-clusters/home`):** default
  path **7.25 GiB** and OOM-killed; `--chunk --jobs 6` **3.36 GiB**, exit 0, 209 s. So the
  single-process path costs ≈**195 MiB per app** — at 100 apps it needs ≈19 GiB, which no
  8 GB host has. `--jobs` is the knob: peak ≈ jobs × ~560 MiB.
- **GC cannot bound it.** `GOMEMLIMIT=3GiB` still reached 5.6 GiB and was still rising;
  `GOGC=25` changed the peak by 3 MiB. The memory is live data (the app map), not
  collectable garbage, so a soft limit only slows the climb.
- **The cost is the `apps` map, not serialisation.** Peak for `--expr adapters.flux.output`
  and for `--expr adapters.flux.output.apps` differed by 7 MiB (0.1%): namespaces,
  kustomizations and shared HelmRepos are negligible. The rendered payload on disk is 516 KiB,
  i.e. ≈14 000× smaller than the peak — the value graph, not the JSON string, is the cost.

## 3. Serialization hazards

### 3.1 The overlay bound a shared name (fixed in `03c8aba`)

`mxc::cue::render` writes a generated overlay `zz_<plane>.<pid>.cue` into the cluster
root, binds the plane (`#Bind & {cluster: ...}`), exports one expression, then deletes
the overlay. CUE loads every `.cue` file of a package at once, so all live overlays in
one root unify with each other.

Until `03c8aba` each overlay bound the shared top-level name `adapters`. Two renders at
the same time therefore unified each other's `appFilter` and failed with:

```text
adapters.flux._filter: 2 errors in empty disjunction
```

Fix: the binding lives under a per-process field `_zz<pid>`, and the caller expression
is rewritten onto it (`adapters.` → `_zz<pid>.`). See `mxc::cue::render` in
[module/mxc-cue.just](../module/mxc-cue.just).

### 3.2 The aggregators were rewritten in place (fixed in `03c8aba`)

Two files are written by the recipe after the write loop, from what is on disk:

| File | Content |
|---|---|
| `.mxc/flux/apps/kustomization.yaml` | index of the app directories this output type produced |
| `.mxc/flux/bootstrap/kustomization.yaml` | install-stage list of the staged app halves |

With `--jobs > 1` several children rewrite both files. A plain redirect let a reader
see a half-written file. Fix: the recipe writes `.tmp` and promotes it with `mv`, which
is atomic on the same filesystem. Content stays correct: a child writes its own app
directory before it writes the index, so the last index write follows every app write
and lists the complete set.

### 3.3 Remaining assumption: one app writes one directory

The parallel path is correct because a child writes only its own directory
`<root>/.mxc/flux/apps/<ns>/<app>/`. Stale-directory pruning and the legacy flat-layout
removal run only on a full export (no selector), so a child never deletes the output of
another child.

Two surfaces break the one-directory rule by design:

- the namespace-level files `<ns>/namespaces.yaml` and `<ns>/helmrepo-<name>.yaml`;
- the two aggregators of §3.2.

Both are safe today because their content does not depend on which app writes them:
the namespace document, and the chart repository declaration. Check that property
before you change an owner rule. If a change makes an app write outside its own
directory, the parallel path becomes unsafe.

## 4. How to measure a change

Run in the cluster directory. `.envrc` exports `MXC_TARGET`, so no `-d` flag is
needed:

```bash
cd mxc-clusters/home
time cue export -e gateEnabled
time just mxc::export <one-app>
time just mxc::export --chunk --jobs 6
```

| Command | Isolates |
|---|---|
| `time cue export -e gateEnabled` | the fixed cost: start, package load, unify. `gateEnabled` is one concrete package-level field in `commons.cue`, and it forces no adapter. This number is the floor of every other measurement. |
| `time just mxc::export <one-app>` | the full per-app path: four CUE processes plus the write loop. Compare it with the first command to see what the projection and the extra index queries cost. |
| `time just mxc::export --chunk --jobs 6` | wall time of the whole plane at the chosen width. Compare it with the per-app time × app count to see the parallel efficiency. When the values are close, the run is load-bound and more jobs will not help. |

Rules:

- Run the first command twice. The first run reads the packages from disk; the second
  run finds them in the file-system cache.
- Do not run a full chunked export to test a small change. Measure one app and the
  gate expression first.
- A run that hangs is a defect, not slowness. Stop it and read
  [ADAPTER_PERFORMANCE_TODO.md](ADAPTER_PERFORMANCE_TODO.md).

## 5. Open bottlenecks

1. **One process per app, no shared compile.** One app's render needs no other app, but
   CUE has no build cache, so every child parses the same closure. A wider `--jobs`
   buys cores, not load. Candidates: one process that exports many apps, or a
   persistent CUE server.
2. **Three index queries per child.** `mxc::_app-resolve`, the plane probe and the
   `SEL_OF` lookup each export `APP_INDEX_EXPR`. That is ~1.8 s of the ~8 s child cost
   for the same answer. The parent holds the index already and can pass the resolved
   `namespace`, `appName` and plane to the child.
3. **No ETA and no timeout.** `03c8aba` removed the `[n/total]` counter. A chunked run
   prints one ✓ line per app in completion order and nothing else, so a stall looks
   like a slow run. There is no wall-clock cap on a render either.
4. **The aggregators are recipe-side.** Both files of §3.2 are written by shell in
   [module/mxc.just](../module/mxc.just). A cycle blocks the move into the adapter: the
   adapter must never enumerate the app inventory while it builds one app's `files`.
5. **`--sel` is a comprehension guard, not a separate evaluation root.** `#Projection`
   iterates the whole `cluster.apps` map and skips the other apps at
   `if _filter == "" || _filter == appKey || _filter == "\(catKey)/\(appKey)"`. The
   other apps' `#AppAdapter` bodies stay unforced, so their work is skipped. The
   cluster, the schema closure and the loop are still loaded and evaluated. That is
   why a one-app render costs 6.3 s: nearly all of it is load.
6. **`--jobs` is flux-only and unbounded above.** No validation caps `N`, and no
   measurement exists for the point where memory overtakes wall time on the large
   cluster.

## 6. Cross-references

| File | Holds |
|---|---|
| [ADAPTER_PERFORMANCE_TODO.md](ADAPTER_PERFORMANCE_TODO.md) | failure catalogue (cycle, stack overflow, cluster unification, forced optional reads), open work, rules for adapter work |
| [../../docs/ARCH_DECISIONS.md](../../docs/ARCH_DECISIONS.md) | AD-029 (lazy adapters, the cost of an eager binding), AD-033 (one process per app, `--jobs`), AD-046 (output types, the 37-app measurements) |
| [module/mxc.just](../module/mxc.just) | `mxc::export`: chunk loop, `--jobs`, aggregator writers, stamp cache |
| [module/mxc-cue.just](../module/mxc-cue.just) | `mxc::cue::render`: overlay, per-process binding, expression rewrite |
| [module/adapters/flux/projection.cue](../module/adapters/flux/projection.cue) | `#Projection`, `appFilter`, the namespace and repository owner rules |
