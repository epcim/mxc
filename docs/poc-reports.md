# Adversarial PoC Reports — timoni plane, cuex evaluator, parameter→OpenAPI (2026-12-08)

*Executed parent-side (subagent spawning broken session-wide); briefs unchanged; all claims re-runnable — see docs/second-pass-prompt.md for the independent verification pass.*

---

# PoC A — timoni plane cheapness

# PoC A Report — "a timoni plane is a CHEAP spike for MXC" (adversarial)

*Executed parent-side (subagent spawning broken: every model/agent fails at spawn). timoni v0.38.0 binary (client 0.38.0, embedded CUE 0.18.0), downloaded from the GitHub release per the API asset list. All work in /tmp/poc-timoni; MXC repo read-only.*

## What worked (commands + real output)

1. **Binary install** — `api.github.com` asset URL → `timoni_0.38.0_linux_amd64.tar.gz` → `client: 0.38.0, cue: 0.18.0`.
2. **Local modules are first-class** (`file://` paths in bundles — `docs/bundle.mdx` "Referencing local modules"): `module: url: "file://modules/demo-app"`, path computed relative to the bundle file; version/digest ignored, `0.0.0-devel`. **The biggest threat to "cheap" (OCI-only requirement) is refuted.**
3. **`timoni bundle vet -f bundle.cue`** → `bundle is valid` (0.12 s).
4. **`timoni bundle build -f bundle.cue --output-dir out`** → both instances rendered (0.45 s, 2 instances): kustomize-style tree, one dir per instance, one file per resource (`apps_v1_deployment_web.yaml` …). 4 resources per instance (SA, ConfigMap — with a content-hash name `web-81342238`, the `#ImmutableConfig` mechanism visible — Service, Deployment).
5. **Fully-resolved values land**: `web` (MXC-shaped concrete values) → `replicas: 2`, `image: docker.io/nginx:1.41.0@sha256:…`, `Service port: 8080`.
6. **Defaults carry minimal instances**: `web-secondary` (values: message only) → `replicas: 1`, `port: 80`, default image — the free second gate (values validated against module `#Config` at build) works.
7. **`timoni fmt --diff bundle.cue`** exit 0 — the CI format gate is real.

## What fought back

1. **[P1 — false-confidence image references]** `images.cue` pins static digests; overriding only `image.tag` yields `nginx:1.41.0@sha256:db35…` where the digest belongs to the *default* image (1.31.4-alpine). Offline nothing validates the pair — the wrong-digest reference would ship silently. **Integration rule: MXC must emit the full repository+tag+digest triple (resolved at MXC compile) or leave images entirely to module defaults — never half-resolved.**
2. **[P2 — module-name DX]** `timoni mod init` with a path-like name produced `module: "timoni.sh/./modules/demo-app"` which **passes `bundle vet` but fails `bundle build`** with an obscure `cannot format fixed file … invalid path element "."`. One-line fix (module.cue + the timoni.cue import), but the failure mode is misleading — CI must run `timoni mod vet`, not rely on bundle vet.
3. **[Not tested — no cluster]** apply-time ordering (map order + readiness waits, no dependency edges) and drift exit codes are documented-only here; build is concurrent and order-independent by design.

## The mapping-layer question (the "cheap" crux)

The module's `#Config` reads like an MXC facet: `image!`, `replicas: *1 | int & >0`, `service.port`, `resources`, `tolerations`, `affinity`, `nodeSelector`. For container-shaped apps the mapping to MXC's resolved app state is **near 1:1**. MXC-only facets (`expose`/ingress, storage/PVC, flavor) have no blueprint templates — module-dependent — and `flavor`/cross-app refs correctly stay MXC-side (fully resolved before the bundle; timoni never sees them). For third-party modules a per-module mapping is needed — **the same problem class, and the same shape, as helm `values` vs `values.schema.json` today — not a new tax.**

## Verdict

**SURVIVES WITH CONDITIONS.** "Cheap" is honest for the plane itself; the module side is where the real work is.

- Plane (projection emitting `bundle.cue` + per-instance fully-resolved values, `timoni?` engine block for module/namespace/name): **small** — comparable to an existing plane.
- Correctness rules learned: full image triple (P1 above); `mod vet` in CI; `file://` for dev, `oci://` + version(+digest) for published modules.
- The real work is **an MXC-canonical module family** (app-template equivalent: ingress, PVC, env, probes) — a mini mxc-library, **medium effort, optional** (third-party modules usable instead, same as helm charts today).
- Ordering/apply semantics: fine for MXC's use (MXC stays the source of order via bundle instance sequencing; apply ordering is timoni's documented map-order + readiness model — verify on a real cluster before relying on installStage-like flows).

---

# PoC B — cuex warm evaluator + standalone importability

# PoC B Report — cuex warm evaluator + standalone importability (adversarial)

*Executed parent-side (subagent spawning broken session-wide). Go 1.27.3; cuelang.org/go v0.18.0 (warm experiment) and github.com/kubevela/pkg v1.11.2 (cuex experiment, separate modules to avoid version coercion). Scratch: /tmp/poc-cuex; MXC repo read-only. Real MXC target: demo/cluster-standalone (with vendored mxc).*

## Experiment 1 — warm-process hypothesis (the load-bearing claim)

Plain **cue-go** (no cuex), loading the real MXC demo package once:

| Step | In-process | Fresh `cue` CLI (per invocation) |
|---|---|---|
| load (fixed cost) | **121 ms, paid ONCE** | paid every process |
| E1 first small query (`cluster.clusterName`) | 20 µs | 186–292 ms |
| E2 deep walk of `cluster.apps` (45 leaves) | 660 µs | 151–198 ms |
| E3 re-query of E1 | 51 µs | (same as E1) |
| E4/E5 apps-map MarshalJSON ×2 | 735 / 657 µs | (same as E2) |

**Mechanism: CONFIRMED.** After the single load, in-process evaluations cost microseconds–milliseconds; every CLI invocation re-pays the fixed cost. **Scale caveat, honestly:** this demo target is small (~0.2 s CLI floor); the ~6 s floor belongs to the big-cluster closure — the PoC proves the amortization mechanism, and the absolute extrapolation rests on EXPORT_PERFORMANCE's measured fixed-load-dominates model. A follow-up on the real cluster-home model would confirm absolute numbers.

**Bonus finding (E6):** full-tree MarshalJSON fails — `adapters.kluctl.cluster.clusterName: cannot convert incomplete value` — the adapter bindings carry incomplete constraint values. **The expression-export discipline is mandatory, not stylistic.**

## Experiment 2 — cuex standalone reality

- **Provider roundtrip works outside KubeVela**: `import "vela/base64"` → `base64.#Encode & {$params: "mxc-poc-secret"}` → `$returns = "bXhjLXBvYy1zZWNyZXQ="` ✓. **No KubeVela context injection required.** Compile #1: 1.4 ms; warm #2: 0.6 ms.
- **Provider calls are not fine-grained**: 100 provider calls in one value = **1.27 s (~12.6 ms/call)** — suitable for coarse side effects (one NetBox query), not per-field use.

### What fought back (dependency reality)

1. **kubevela/pkg v1.11.2 pins cue v0.14.1** — not current; importing cuex drags an old CUE or forces version juggling.
2. **The replace-directive trap**: their `go.mod` replaces (notably `sigs.k8s.io/apiserver-runtime => github.com/kmodules/...`) are ignored when consumed as a dependency — the build breaks (`GenericConfig.Version undefined`) until the consumer replicates the replace block.
3. **Dependency drag: 398 modules** incl. k8s.io/apimachinery, client-go, controller-runtime, cluster-gateway, apiserver-runtime, otel — the `cuex` package file-level imports the kube provider chain regardless of which compiler constructor you use.

## Verdicts

- **Warm-process amortization: SURVIVES** (mechanism proven on a real MXC package; scale extrapolation consistent with the measured model).
- **cuex standalone: SURVIVES-WITH-CONDITIONS (heavy)** — works without context injection, but the consumer inherits KubeVela's dependency world (replaces + 398 modules + cue 0.14.1).

## Meaning for Phase 6

**Revised recommendation:** the warm evaluator needs **plain cue-go only** — proven sufficient by experiment 1, zero extra dependencies. **cuex adds value only when provider side-effects are actually needed** (NetBox/cluster-state reads in the data-plane), and that import should be isolated to the side-effect-bearing component, budgeted at ~400 modules, with the replace block replicated and pinned. The "cuex as the evaluator" framing narrows to: *cue-go for evaluation, cuex optionally bolted on for provider calls.*

---

# PoC C — parameter→OpenAPI lossiness

# PoC C Report — parameter→OpenAPI "cheapest borrow" (adversarial)

*Executed parent-side. cue CLI v0.17.0 and v0.18.0 (installed via go install); wrapper package inside a copy of the MXC module (/tmp/poc-openapi/mod — repo read-only); `cue export --out openapi` against definition-only wrappers.*

## Bisect results

| Target | cue 0.17 | cue 0.18 |
|---|---|---|
| `#Network` | exports but **hollow**: `#Network props: []`, orphan `vip`/`vlan`/`lb_pool` sub-defs unreferenced, no defaults/enums (1,621 bytes) | **faithful**: all 7 fields (`dns, domain, lb_pools, location, site, vips, vlans`) |
| `#AppIdentity` | **BLOCKED** — `explicit error (_|_ literal) in source` | **BLOCKED** — same |
| `#Cluster` + `#Defaults` | **BLOCKED** (transitive: `apps` → `#App` → `#AppIdentity`) | not re-run (same root cause) |

**Root cause of the block:** the bridge comprehensions inside `#AppIdentity` (`if context != _|_ {values: context}`, `if contextSchema != _|_ {valuesSchema: contextSchema}` — the AD step-1 bridges) make the definition unexportable to OpenAPI. Identical on 0.17 and 0.18 → **a schema-shape blocker, not a tooling version issue.**

## Additional findings

1. **The exporter recipe does not exist in any current justfile** — the committed `docs/generated-schema/*.json` files are orphans of a removed recipe (consistent with the AGENTS.md command-drift finding; `mxc::schema-export` does not resolve).
2. **cue 0.17's exporter hollows out pattern-labeled contracts** (`#Network`'s `[string]: vip`-style fields collapse to empty properties with orphan sub-defs) — cue **0.18** exports them faithfully. The exporter must run on ≥ 0.18 (the repo already declares a 0.17+ floor; the sandbox CLI was 0.16 — three-way drift).
3. Defaults and disjunctions did not survive even in the faithful 0.18 export of `#Network` (no `default`/`enum` keys observed) — worth a dedicated pass on 0.18 for KubeVela-parameter-grade contracts.

## Verdict

**SURVIVES-WITH-CONDITIONS — heavier than "cheapest".** The claim "MXC already has the exporter, it just doesn't run it per definition" is refuted in all three parts: the recipe is missing (drift), the core app contract is **unexportable** until the bridges move behind a projection, and faithful output requires cue ≥ 0.18.

**Conditions to ship:**
1. **Bridge-free export views** (Phase-1-class schema work): restructure so the exported contract excludes the `context→values` bridges — generate from a bridge-free projection/wrapper. **Convergence bonus:** this is the *same* view the KubeVela definition factory needs (stack `contextSchema` → `parameter:` blocks) — one restructure unblocks both.
2. **cue ≥ 0.18 toolchain** for the exporter (and pin it; the repo floor predates the faithful exporter).
3. **Recreate the exporter recipe** (`schema-export`-class) and wire it per definition, with the generated artifacts gated in CI.
