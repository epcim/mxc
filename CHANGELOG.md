# Changelog

## [Unreleased]

### Fixed

- **Kluctl `#Projection` no longer writes its DNS-name rule back into `cluster.apps`**: the validation comprehension iterated `cluster.apps` and unified `appName: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"` into the same inventory, which makes `cluster` a cyclic fixpoint (the hazard `schema/mxc/cluster.cue` documents). Once a category held more than two apps, CUE v0.17 failed to resolve an *unrelated* disjunction in that value and reported a valid `kubernetes` secret binding as `empty disjunction` / `kind: field not allowed`, so no cluster with that binding could export the kluctl plane. The rule now sits on the projection output (`apps: [AppKey=string]: appName: =~…`), which is the same vertex the app's `appName` converges to, so the check still fails a non-DNS name at the app; the now-dead adapter-list proxy (`_adapterList`, always `["kluctl"]` — no model declares `adapter:`) and the `list` import are gone.

### Changed

- **Project definition & positioning (README, AGENTS.md)**: MXC is now explicitly defined as **not a configuration management system** (and not a Crossplane / CM / IaC replacement). The problem statement was restated: an application deployment is never just the application — it spans adjacent platform resources (cloud load balancers, RDS databases, DNS) and app-native config files (which do not belong inlined in Helm values), all cross-referencing shared IPAM, subnets, and domains. MXC's role: compile that cross-referenced parameter graph once and project it to the deployment engines already in use. Added a compact "What MXC Is — and Is Not" table to the README top: each application releases as an **OCI package** (not just Helm values / K8s manifests, and not Crossplane resource definitions); values follow **each tool's own upstream schema** (e.g. a native `fluxcd:` block); MXC fills the boilerplate defaults, extended at cluster/location level; released packages are fetchable, extendable, and overridable by other users the same way; and there is **no engine lock-in** (ArgoCD↔Flux CD, Terraform↔any IaC). Extended the same block with the four-line flow: vendor upstream schemas for CUE validation; start from the basic `#App` schema; assign app schemas as named instances into multi-location / multi-cluster layouts; generate the actual artifacts (Terraform variables, Kluctl deployment files, AWS resources, Flux CD resources, ArgoCD resources). Added the "what it is" statement to the same block — and now also as the README's top definition in compact form: MXC is an open-ended project, built while it is being used; the unit is the **application package** — an application, or a set of microservices forming one, with its instances — bundling every definition needed to deploy, instantiate, and configure it; only the wrapper is MXC-custom, the resources inside are upstream schemas and formats (or their pieces); the CI/CD is generated from the package, and MXC tooling orchestrates, publishes, and uses these packages within CI/CD systems.
- **Agentic instruction files synced (AGENTS.md, CLAUDE.md, GEMINI.md, `.agents/skills/mxc/SKILL.md`)**: every agent-facing file now carries the same canonical definition — the extended "not a CM system / deployment is never just the app" intro, the 30-second "What MXC is — and is not" block (parameters compiler, OCI package per app, upstream-schema values, boilerplate defaults, no Crossplane/CM replacement, no engine lock-in), and the four-line operating flow. Previously only AGENTS.md carried the updated definition; the rest still had the stale one-line opener.
- **Removed lowercase duplicate agent files (`.agents/agents.md`, `.agents/gemini.md`)**: stale older forks of the root `AGENTS.md` / `GEMINI.md`; canonical content lives in the uppercase root files and `.agents/skills/*/SKILL.md`. Agent instruction files use uppercase names only (`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `SKILL.md`).
- **README maturity declaration (Scope & Ambitions)**: MXC now declares itself honestly: immature, unfunded, an example — you may use it or not; you do not need it as a project, you need it as a tool, and you form your deployments on your own. It fetches upstream schemas, binds them with your configuration, and leverages CUE to validate — a values/configuration delivery system, existing because earlier standards were not flexible enough for complex microservice deployments.
- **Adapter-layer design review report (docs/adapter-design-review.md)**: three parallel read-only reviewer audits plus parent-side verification. Confirms the defaults-in-adapters design flaw where it is real (app-template upstream schema fetched/pinned but never wired into validation; kluctl Jinja plane environment-specific defaults incl. dead `template:`/`flavors:` blocks; O(N²) Flux owner election; 3–6 full-graph CUE evaluations per lifecycle command; app-over-cluster defaults merge semantics gap) and refutes it for the Flux HelmRelease case (upstream publishes no defaults; the concrete adapter tail is the documented AD-030 design). Also documents verified CI/doc drift (CI `test` entry runs a 7-check subset, not `mxc::test::all`; AGENTS.md references `mxc::validate`/`mxc::build`/`mxc::diff` which do not resolve) and the relocation blockers/first moves for the future fix pass.
- **Performance knowledge consolidated & compared (docs/perf-design-comparison.md, docs/fix-phase-prompt.md)**: the new `docs/EXPORT_PERFORMANCE.md` / `docs/ADAPTER_PERFORMANCE_TODO.md` (measured cost model, `--jobs` parallel path, serialization hazards, failure catalogue) were cross-checked against the design review by a read-only reviewer subagent. Verdicts: the O(N²) owner-election *cost* claim is refuted (guard ordering + measured model prove the comprehensions read already-required values — sub-second at N≈40); the process-count claims reconcile (the kluctl double render is the only full-plane redundancy); a **new live hazard** found — `APP_INDEX_EXPR` has already drifted semantically between `module/mxc.just` and `module/mxc-kluctl-plane.just`. The design review carries a Corrections section; the full session output is the handoff brief `docs/fix-phase-prompt.md` (upstream-schema validation for every `#App` key, versioned schemas with per-deployment pinning incl. frozen engine pins, online/fetched acquisition modes, phased remediation plan, acceptance criteria).
- **NetBox / Backstage data vision documented (README, AGENTS.md, docs/fix-phase-prompt.md)**: the `#Network` definitions are now documented as **NetBox IPAM data in minimalist, repo-resident form** — NetBox can be the source for cluster/location networking, and a future adapter direction exports compiled data back into NetBox. Because every field behind a known API/schema is end-to-end documented, derived artifacts become possible: IP/port connection matrices built from NetBox + application data, stored into Backstage or rendered as diagrams, or read back from Backstage with the right tooling. The fix-phase prompt's Phase 6 evaluation now carries this data-plane direction as a constraint on the adapter decision.
- **Engine comparison: MXC vs timoni / KubeVela / K0rdent (docs/engine-comparison.md)**: decision-grade positioning — MXC is upstream of all three (parameters compiler feeding render/deploy engines), timoni is the closest cousin and the existing proof of the Phase-6 "Go binary + CUE engine" direction (integrate as a cheap export plane emitting `bundle.cue`; do not adopt its module format yet), KubeVela is the strongest complement ("definition factory": MXC generates CUE definitions from mxc-library stacks and projects `#App` to Application CRs), and k0rdent stays scoped to fleet/CAPI service-catalog scenarios rather than the general deployment style.
- **Adversarial PoC results merged into docs/engine-comparison.md and docs/fix-phase-prompt.md** (executed parent-side after session-wide subagent spawn breakage; briefs unchanged): PoC A (timoni plane) — survives-with-conditions: `file://` local modules work (OCI-only threat refuted), new P1 rule that MXC must emit the full image repository+tag+digest triple (tag-only overrides silently pair with stale module digests), `timoni mod vet` in CI; PoC B (cuex) — warm-process mechanism confirmed on a real MXC package via plain cue-go (load once 121 ms, then µs–ms per expression vs 0.15–0.3 s per fresh CLI), cuex imports standalone but drags 398 modules + replace-block replication + cue 0.14.1 + ~12.6 ms/provider-call → recommendation narrowed to "plain cue-go evaluator, cuex only for provider side-effects"; PoC C (parameter→OpenAPI) — refuted-as-stated: exporter recipe missing (drift), `#AppIdentity` bridges hard-block OpenAPI export on cue 0.17 and 0.18 alike (transitively `#App`/`#Cluster`/`#Defaults`), `#Network` hollow on 0.17 / faithful on 0.18 → new fix-phase item 1.9 (bridge-free export views, cue ≥ 0.18, recreate the exporter recipe; the same view feeds the KubeVela definition factory). Bonus finding: full-tree export fails on incomplete adapter constraint values — expression-export discipline is mandatory.
- **README "Possible Integrations" chapter + PoC reports persisted + second-pass prompt (README, docs/poc-reports.md, docs/second-pass-prompt.md)**: the human-facing integration guide with short examples per plane (timoni bundle emission incl. the image-triple rule, KubeVela definition factory + Application CR, the warm Go evaluator, K0rdent MultiClusterService, the NetBox/Backstage data plane); the three adversarial PoC reports merged durably into `docs/poc-reports.md`; and `docs/second-pass-prompt.md` — the handoff for a stronger agent to independently re-verify every claim, close the open caveats (KubeVela CNCF level, vela/op inventory, K0rdent field shapes, OpenAPI enum/default fidelity), and do the design work only sketched so far (item 1.9 bridge-free views, definition factory, timoni plane contract) — with an explicit anti-rubber-stamp rule.
- **TODO.md §3 (PoC-derived implementation items) + second-pass prompt verdict table**: TODO.md gains a 2026-12-08 pointer and §3 — Task 3.1 (timoni plane: bundle emission, image-triple rule, `timoni mod vet` CI gate, `file://`/`oci://` modes), Task 3.2 (warm plain-cue-go evaluator; cuex budgeted for provider side-effects only; scale confirmation open), Task 3.3 (bridge-free export views + exporter recipe revival + cue ≥ 0.18 bump — fix-phase item 1.9). `docs/second-pass-prompt.md` now embeds the full PoC verdict table as its claims-to-refute section.
- **Adapter disposition query added to docs/second-pass-prompt.md (mission §4, deliverable 4)**: the smarter agent must now answer improve/simplify/replace/deprecate per adapter (flux — post-Phase-1 thinness and GitOps-vs-push delivery model; kluctl — migrate the Jinja plane to CUE vs deprecate in favor of flux+timoni; helm/app-template — the measured thin-projection gap after 1.1; kustomize — overlay survival; argocd — implement-or-drop honestly; catalog/servicecard/secrets — maintenance spot-check; plus the layer-engine recommendation: per-command CUE vs persistent plain-cue-go evaluator vs Go/native), bound to the byte-stable value surfaces, alias windows, phased deprecation, and measured-evidence rules. The disposition matrix is a required deliverable.
- **Bootstrap framing corrected in the adapter disposition query (docs/second-pass-prompt.md mission §4)**: kluctl is explicitly the **bootstrap plane** (its genuine role: laying the cluster foundation incl. the Flux controllers, before pull-based GitOps can take over — flux cannot bootstrap itself), so the disposition question is "who owns bootstrap" (kluctl with a CUE-migrated minimal bootstrap surface vs a timoni bootstrap bundle vs raw manifests), and the flux delivery-model question is now split honestly: bootstrap is inherently push, day-2 may be pull or push — one applier for both phases, or two.
- **Adapter disposition query restructured (docs/second-pass-prompt.md mission §4)** per operator clarification: the **implementation mechanism is the primary question** (§4A: keep per-command CUE adapters vs simplify via Phase-1 thinning vs replace — persistent plain-cue-go evaluator, cuex-based, generated code, or per-plane native integrations; adapters may not regrow defaults), with the per-plane dispositions second (§4B) — now including the **timoni plane as an explicit add-candidate** (PoC-verified, incl. the bootstrap role) and the kubevela plane (gated on bridge-free views).
- **Operator recommendation recorded — kluctl for the bootstrap role (docs/second-pass-prompt.md §4B)**: fast, CLI-first, repeatable — currently unbeatable for the bootstrap loop per the operator (2026-12-08). Framed as a **recommendation, not a rule**: the disposition stays open, the second-pass agent evaluates the alternatives (timoni bootstrap bundle, raw manifests) on their merits with the recommendation as the starting point, and the kluctl plane work is scoped regardless (CUE-migrate only the bootstrap surface; vars merge and overlays stay unless the disposition says otherwise). Includes the KubeVela-vs-K0rdent head-to-head (app-first vs cluster-first), concrete `#App` engine-block integration sketches (AD-028/041/042 compliant), catalog-vendoring notes, and verified release facts (timoni v0.38.0 single-primary-maintainer; KubeVela v1.11.2 CNCF; K0rdent kcm v1.13.0 + catalog repo + terraform-provider-k0rdent) via the GitHub API. The fix-phase prompt Phase 6 comparison set now names timoni and KubeVela explicitly.
- **README "Related Projects" section (timoni, KubeVela, K0rdent, Crossplane, Cuestomize)**: each positioned as a consumer of MXC output — a plane in the adapter model, not a rival — with the how-MXC-complements-it angle per project and a pointer to the full `docs/engine-comparison.md` evaluation.
- **KubeVela CUE-X deep-dive added to docs/engine-comparison.md** (architect-investigator subagent + parent verification against locally cloned kubevela/pkg, kubevela/kubevela and the docs site): the "MXC too primitive/specific vs full OAM" concern is settled as **scope mismatch, not thinness** — MXC holds estate-wide typed inventory (cross-app compile-time references), IPAM-as-data, and topology-parameter inheritance that OAM deliberately lacks, while the two genuine gaps (per-facet auto-OpenAPI parameter contracts; fixed trait enums) are borrowable via the parameter→OpenAPI convention and the definition factory. Verified: cuex = the provider-injecting CUE runtime at `kubevela/pkg/cue/cuex` (providers kube/http/util/base64/cue/debug), definition `parameter:`→OpenAPI auto-conversion, `vela-templates/definitions/` registry. Leverage list, integration architecture (MXC compiles and never executes; KubeVela receives already-resolved values), and remaining caveats documented.
- **timoni feature inventory verified and merged (docs/engine-comparison.md)** (reviewer subagent against a local clone of timoni at exactly v0.38.0): MXC's gains are concrete — SSA apply with inventory-tracked GC/prune and interrupted-upgrade resume, CI-native drift gates (exit 0/1/2, secret-masked), `bundle build --output-dir` render parity with `mxc::build`, `bundle vet` fitting the export test layer, `#ImmutableConfig` rollouts, cosign signing + SLSA provenance, and `bundle update` policy-scoped module bumps. Corrections recorded: multi-cluster now exists (push-based CLI Runtime); bundles have no inter-instance dependency edges (MXC stays the source of order); Helm interop is indirect via flux-aio + in-cluster Flux (cannot replace the flux plane); no native kustomize support. The `timoni?` engine block gains the required `name` (bundle ownership key), version+digest pinning, and a mode rule: consume via `timoni bundle apply` from CI — the Flux-templating variant forfeits the features being integrated for. Runtime value/secret injection stays out of MXC-emitted bundles (conflicts with the compile-time, provider-neutral contract).
- **Plan updates (docs/fix-phase-prompt.md)**: the mission now carries the estate-continuity positioning anchor (one parameter graph across locations, clusters, and non-cluster surfaces — AWS, Terraform, NetBox — the axis no engine covers); Phase 6's Go-binary alternative now names **direct cuex library import** (`kubevela/pkg/cue/cuex`, Apache-2.0, provider-call convention, Go-layer-only, version-pinned); and the data-plane direction names cuex as the natural engine for NetBox/Backstage flows (optional online mode, never breaking offline-first). The engine-comparison doc also clarifies timoni's posture: a destination plane with engine-owned coordinates (like `flux.helmChart`), not a `kustomize:`-style fix-up key — timoni-plane apps are backed by real timoni modules, and MXC's values tree/overlays do not project into them.
- **Cannot-take list + engine schema tracking (docs/engine-comparison.md, fix-phase-prompt.md)**: documented what MXC must not absorb from timoni/KubeVela/K0rdent (runtimes/control planes, the templated-CUE dialect as internal model, timoni's module format as MXC's package format, runtime value/secret injection, weaker Helm/kustomize interop, push-target multi-cluster, `context` injection — with cuex as the single sanctioned Go-layer library import), and specced concrete catalog entries for engine-schema tracking: KubeVela CRDs at `charts/vela-core/crds/` (pinned v1.11.2), timoni per-module `config.cue` via a new `oci` catalog source type (version+digest) — new fix-phase work item 2.6.
- **timoni plane implemented (module/adapters/timoni/, #AppIdentity.timoni?, demo fixtures)** — PoC A recommendation executed: a new AD-041 plane emitting one bundle fragment per bound app under `.mxc/timoni/apps/<name>.yaml` (YAML is CUE-loadable; fragments unify into one `timoni` bundle; the bundle head — apiVersion + clusterName — rides the lexicographically first bound app so fragments never conflict; `appFilter` parity with the other planes; presence-test idiom, no `//` fallbacks). The `timoni?` engine block (AD-028/042: name, module, version, values, namespace) carries the PoC-A rules in its schema docs (full image repository+tag+digest triple; file:// dev vs oci://+version published). Proven end-to-end: `cue vet` clean (module + demo), `just mxc::export --adapters timoni -d mxc/demo/cluster-flux` writes the fragment, and `timoni bundle vet` validates the real emitted file; flux regression-checked; `demo/cluster-flux/check.cue` carries new assertions. Fixture also added illustratively to `demo/cluster-standalone` (whose committed bindings are non-evaluating legacy, like its kluctl/argocd/catalog siblings). Noted: `demo/cluster-standalone`'s vendored mxc is a symlink to the live module, while `cluster-flux` vendors physically (synced).
- **argocd plane marked NOT IMPLEMENTED (module/adapters/argocd/bind.cue, docs, AGENTS.md)** — operator decision 2026-12-08: dormant until real demand; `#Bind` stays for discovery only; do not extend. `docs/adapter-selection.md` now carries a per-plane status block (flux enabled deployer; timoni push-based CLI plane; argocd NOT IMPLEMENTED; kluctl bootstrap/deferred), and AGENTS.md §5 records both decisions (with a note that the `deployment`-selector text there is historical — applicability is engine-block owned, AD-041). TODO §3.1 → in progress (🟨): plane + engine block + fixtures landed; remaining: image-triple enforcement point, `timoni mod vet`/`fmt --diff` CI gates, optional module family.
- **Vendored-mxc symlinks eliminated (demo/{cluster-kluctl,cluster-standalone,cluster-homelab,chart-boilerplate})**: the four `cue.mod/pkg/github.com/epcim/mxc` entries that were symlinks to the live `module/` (git mode 120000 — violating the self-containment rule) are deleted and replaced with physical copies, matching the cluster-flux/pkgflat/pkgsplit pattern. `**/cue.mod/pkg/` (already in .gitignore) keeps all vendored content local-only sync state — git never carries it. Validated: zero symlinks remain under any `cue.mod/pkg`; the new `demo/cluster-kluctl` (the bootstrap-plane demo) vets clean with its physical copy; the CI gate (`just -f mxc.just test`) exits 0. Host-side follow-up: `git rm --cached` the committed symlink (and optionally the tracked physical copies in cluster-flux/pkgflat/pkgsplit) — gitignore cannot untrack what is already committed.

## [0.1.7] - 2026-08-25

### Added

- **Unified Topology & Location Hierarchy (`schema/topology.cue`)**:
  - Defined `#Topology` root document (`apiVersion: *"topology.mxc.cue/v1alpha1"`, `kind: *"Topology"`).
  - Defined recursive `#Location` schema (`location?: [string]: #Location`, `cluster?: [string]: #ClusterMxc`).
  - Standardized parameter cascading (`platform`, `values`, `context`) across `#Topology`, `#Location`, `#Cluster`, and `#App`.
  - Comprehensive multi-location and edge topology tests in `mxc/test/topology.cue`.
- **Universal Container Adapter (`adapters/helm/app-template`)**:
  - Supports base `#App` and containerized `#AppMxc` workloads seamlessly via single-block `isAppMxcSchema` inspection.
  - Safely projects `controllers`, `services`, and `ingresses` when container specifications (`image`, `ports`, `expose`) are present; emits clean value/context overrides when absent.

### Removed / Cleaned Up

- Embed `platform?: #Platform` directly in `#Cluster` (symmetrical with `#App.platform` and `#Location.platform`).
- Removed `#WithPlatform` facet from `schema/cluster.cue`.
- Removed legacy `#ClusterConfig` backward-compatibility alias. Consumers must use canonical `schema.#ClusterMxc`.
- Removed provisional `schema/alpha/` (`#TopologyAlpha`, `#DeployAlpha`).
- Removed unused `#WithNetwork` and `#WithKube` references from base `#Cluster`.

---


### Added

- **Pristine Schema Primitives & Sub-Package Modularization**:
  - Pristine `#Platform` primitive in [`schema/platform.cue`](module/schema/platform.cue) stripped of domain engines. Only defines runtime `env?: [string]: string` and open seams (`...`).
  - Pristine `#App` primitive in [`schema/apps.cue`](module/schema/apps.cue) with optional `appFqdn?: string` (omitted by default for non-exposed workloads) and zero Kubernetes `kustomize` escapes.
  - Composable workload facet [`#AppSpec`](module/schema/mxc/workload.cue) in `schema/mxc/workload.cue` holding container facets (`image`, `ports`, `expose`, `storage`, `secrets`, `k0rdent`, `kustomize`, `helmChart`, `overlays`). Composed cleanly via `#AppMxc: #App & mxc.#AppSpec`.
  - Composable platform profiles ([`#PlatformMxc`](module/schema/mxc/platform.cue), `#PlatformMxcLab`, `#PlatformSimple`) in `schema/mxc/platform.cue`.
  - Isolated Kubernetes network policies under `platform.k8s.networkPolicies` in [`schema/platforms/k8s.cue`](module/schema/platforms/k8s.cue).
  - `#ClusterMxc` composed purely from `#Cluster & #WithPlatform & #WithNetwork & #WithApps`.
- **Standardized `adapter` Field & Multi-Adapter Chaining**:
  - Canonical `adapter: *"kluctl" | string | [...string]` selector with multi-adapter chaining support (e.g., `adapter: ["helm", "kustomize"]`).
  - Documented custom projection topology patterns in [`README.md`](README.md).
- **Automated Migration Suite (`module/migrations/migrate.just`)**:
  - `migrate-0003`: Automated migration from legacy `deployment:` field to canonical `adapter:`.
  - `migrate-0004`: Automated migration from top-level `cluster.networkPolicies` to `cluster.platform.k8s.networkPolicies`.

### Removed

- Removed legacy `#AppSimple` and `#AppCore` backward-compatibility aliases from `schema/apps.cue`. Consumers must migrate using `just mxc::migrate-0002`.
- Removed legacy `deployment` backward-compatibility alias from `schema/apps.cue`. Consumers must migrate using `just mxc::migrate-0003`.
- Removed `#WithPolicies` and `#WithK8sNetworkPolicies` facets from pristine `schema/cluster.cue`. Consumers must migrate using `just mxc::migrate-0004`.
- Relocated inline network schemas (`#WithNetwork`, `#vlan`, `#vip`, `#lb_pool`) and `#WithKube` to `schema/mxc/cluster.cue`.
- Relocated upstream schema sources catalog to `schema/external/index.cue`.

---

## [0.1.5] - 2026-08-24

### Added

#### Decoupled 4-Stage Lifecycle Pipeline & Modular Adapter System (`mxc.just`)

- **4-Stage Symmetrical Lifecycle Verbs**:
  - `export`: Compiles CUE parameters into `vars.yml` (or outputs single application YAML / expressions to stdout with `-t <tag>` or `-e <expr>`).
  - `build`: Renders manifests offline into `.build/`.
  - `diff`: Previews differences between rendered manifests and the live cluster.
  - `run`: Applies rendered manifests to the target cluster.
  - Backward compatibility aliases: `deploy` and `apply` forward directly to `run`.
- **Decoupled Modular Adapters**:
  - `build-kluctl`, `build-kustomize`, `build-helm`
  - `diff-kluctl`, `diff-kustomize`, `diff-helm`
  - `run-kluctl`, `run-kustomize`, `run-helm`
  - Engine-specific flag isolation: Kluctl argument parsing (`-t` translated to `--include-tag`, diff flag sanitization) isolated strictly inside `*-kluctl` adapter recipes.
- **Global Just Environment & Variable Resolution**:
  - `TARGET := env('MXC_TARGET', env('TARGET', 'cluster-home-mxc'))`
  - `BUILD_DIR := env('BUILD_DIR', root + "/.build")`
  - Recipes use `*args=""` so flag options starting with `-` (e.g. `-t hass`) are captured into `$raw_args` and parsed via `argparse` without binding errors.
- **Just Shebang / Silence Rules Enforcement**:
  - Shebang scripts (`#!/usr/bin/env fish`) hide command echoing by default. Defining them without `@` prefix prevents Just from echoing the script body.
  - Non-shebang recipes use `@` prefix to suppress command line echoing.
  - Child recipe calls inside `mxc.just` use `just -q mxc::<recipe>` to guarantee quiet manifest execution.

#### Target Platform Adaptation & Multi-Plane Bindings (MXC-PROP-004)

- **Target Platform Adaptation Schema (`#Platform` & `schema/platforms/`)**:
  - Pristine `#Platform` primitive with open outer seams (`...`) allowing workloads to specify requirements across distinct runtime environments (`k8s`, `compose`, `aws`, `k0rdent`).
  - Scoped domain specifications:
    - `#PlatformK8s` (`schema/platforms/k8s.cue`): Cluster name, namespace, distribution, storage class mapping, ingress annotations, and scoped engines (`kustomize`, `helmChart`).
    - `#PlatformCompose` (`schema/platforms/compose.cue`): Container names, restart policies, network modes, extra hosts.
    - `#PlatformAWS` (`schema/platforms/aws.cue`): AWS regions, account IDs, IAM roles, S3 buckets, and Terraform modules.
    - `#PlatformK0rdent` (`schema/platforms/k0rdent.cue`): Mirantis K0rdent service templates, multicluster routing, and values.
  - Dedicated `schema/mxc/` package: Consolidated MXC reference profile and composable facets (`#ImageSpec`, `#PortsSpec`, `#StorageSpec`, `#KubeSpec`, `#PlatformMxc`, `#PlatformMxcLab`, `#PlatformSimple`).

- **"Rule of Three Buckets" Workload Architecture**:
  - Cleanly separates workload definitions into **Abstract Intent** (`image`, `ports`, `storage: { size, tier }`, `expose`), **Workload Values Payload** (`values` / `context` 1:1 symmetric bag), and **Platform Scope** (`platform: { k8s, compose, aws, k0rdent }`).
  - Polymorphic `values`: Supports arbitrary non-bjw-s structures (native Helm chart values, Terraform module `tfvars`, Docker Compose variables) based on the target adapter without schema restriction.

- **Non-Breaking Escape Hatch Bridging**:
  - `#AppMxc` automatically bridges root-level `kustomize` and `k0rdent` into `platform.k8s.kustomize` and `platform.k0rdent`, ensuring 100% backward compatibility for all existing cluster workspaces.
  - `#WithPlatform` facet added to `#ClusterConfig`.

- **Multi-Adapter Composition & Execution**:
  - Documented pattern for instantiating upstream and local custom adapters inside an open `adapters: { ... }` registry map satisfying `#Projection: { cluster: #Cluster, output: _ }`.

#### Minimal Core Primitives & Composable Facets (MXC-PROP-003)

- **Ultra-Minimal `#App` Core** (`schema/apps.cue`):
  - Stripped out mandatory container baggage. `#App` now captures only core workload identity (`appName`), open rendering engine selector (`adapter: string | *"export"`), sizing (`flavor`), logical tags (`tags`), and parameters (`values`).
  - Open tail (`...`) allows unrestricted downstream domain extensions without schema collisions.
  - Backward compatibility: `deployment` is automatically bridged to `adapter`.

- **`#AppMxc` Container Workload Contract** (`schema/apps.cue`):
  - Pre-composed intent contract unifying `#App` with container lifecycles (`image`), networking (`ports`, `expose`), storage (`storage`), credentials (`secrets`), and platform escape hatches (`kustomize`, `k0rdent`, `helmChart`).
  - Backward compatibility: Aliased to `#AppSimple` and `#AppCore`. Existing workloads compile with zero code changes.

- **Consolidated MXC Reference Facet Package** (`schema/mxc`):
  - Dedicated package (`github.com/epcim/mxc/schema/mxc`) defining `#ImageSpec`, `#PortsSpec`, `#ExposeSpec`, `#StorageSpec`, `#SecretsSpec`, `#ResourcesSpec`, `#KubeSpec`, and platform profiles (`#PlatformMxc`, `#PlatformMxcLab`, `#PlatformSimple`).
  - Open struct tails (`...`) on all facets allow adding rich metadata (e.g. `pullSecrets`, `digest`, custom annotations) without validation friction.
  - Consolidates reference implementation facets into a clean, unified namespace separated from pristine unopinionated core primitives.

- **OCI Package Name Alignment (`mxc` & `mxc-library`)**:
  - `just oci-package` and `just oci-publish` now target exact CUE module identities by default:
    - **`mxc`** (`ghcr.io/epcim/mxc:<tag>`, module `github.com/epcim/mxc@v0`).
    - **`mxc-library`** (`ghcr.io/epcim/mxc-library:<tag>`, module `github.com/epcim/mxc-library@v0`).
  - Legacy aliases (`core` and `library`) are retained as backward-compatible dispatch targets.
  - Aligned [`.github/workflows/publish-oci.yml`](.github/workflows/publish-oci.yml) and [`docs/oci-publishing.md`](docs/oci-publishing.md).

- **Ultra-Minimal `#Cluster` & Platform Facets** (`schema/cluster.cue`):
  - Ultra-minimal `#Cluster` capturing only compute target identity (`clusterName`), environment tier (`environment`), environment variables (`env`), and custom parameters (`values`).
  - Modular, composable infrastructure facets:
    - `schema.#WithKube`: Attaches Kubernetes distribution and cluster runtime settings.
    - `schema.#WithNetwork`: Attaches NetBox-compatible network/IPAM topology, VLANs, DNS, and VIP pools.
    - `schema.#WithApps`: Attaches categorized application workload inventories.
    - `schema.#WithPolicies`: Attaches validated NetworkPolicy definitions.
  - Backward compatibility: `#ClusterConfig` is aliased to `#Cluster & #WithKube & #WithNetwork & #WithApps & #WithPolicies`.

- **Adapter Extension & Wrapping Patterns**:
  - **Pipeline Wrapping (Composition)**: User repositories (like `cluster-home-mxc`) wrap core projections (`kluctl.#ProjectApp`) and append custom transforms directly to `out`.
  - **Self-Projecting Facet Hooks (`#renderHook`)**: Custom traits embed isolated `#renderHook` definitions auto-merged by adapters.
  - **Plugin Middleware**: Open `plugins: [...]` pipeline for dynamic adapter transformations.

---

### Changed

#### Repository and OCI module layout

- The publishable CUE module moved from the repository root to `module/`.
- The CUE module identity remains `github.com/epcim/mxc`; consumer import paths
  such as `github.com/epcim/mxc/schema` and
  `github.com/epcim/mxc/adapters/kluctl` are unchanged.
- Local examples and tests now resolve the core module from `module/`.
- Generated JSON schemas moved from `schema/` to `docs/generated-schema/`.
- Adapter documentation moved outside the publishable module where it is not
  required at runtime.

The core OCI artifact now includes only:

```text
module/cue.mod/module.cue
module/schema/**/*.cue
module/adapters/**/*.cue
module/adapters/**/*.yml
module/adapters/**/*.yaml
```

Repository automation, AI instructions, environment files, CI workflows,
examples, tests, proposals, generated schemas, and publishing configuration are
outside `module/` and therefore excluded from the CUE OCI artifact.

#### Core primitive standardization & values unification

- Renamed `#AppCore` to **`#App`** in `schema/apps.cue` as the canonical primitive for application workload specifications.
- Renamed `#ClusterConfig` to **`#Cluster`** in `schema/cluster.cue` as the canonical primitive for cluster compute targets.
- Standardized on **`values`** as the primary configuration bag across `#App` and `#Cluster` (`values?: [string]: _`).
- Backward compatibility:
  - Added `#AppCore: #App` alias in `schema/apps.cue`.
  - Added `#ClusterConfig: #Cluster` alias in `schema/cluster.cue`.
  - Added automatic bridging between `context` and `values` (`if context != _|_ { values: context }`).

#### Alpha multi-cluster deployment model

- `#TopologyAlpha` now uses the existing `#App` and `#Cluster`
  schemas directly.
- Reusable applications and clusters remain ordinary CUE definitions and
  imports; there is no separate runtime profile registry.
- Package paths are not used as application-profile identities.
- `#DeployAlpha.instances` models one deployable application instance with its
  configuration, dependencies, context, and placement kept together.
- Placement is an explicit, non-empty list of named clusters.
- Instance map keys are canonical names and derive `name`, `instanceName`, and
  `appInstance`. Simple deployments require no extra naming, while advanced
  deployments may override `instanceName`.
- `#BaseAppAdapter` exposes the same identity fallback without changing its
  existing output contract.
- Deployment-specific reference, rollout, and reconciliation policy remains an
  adapter or controller responsibility instead of using hidden schema fields.

Example identity resolution:

```text
appName = kafka
map key = kafka-ce
name = kafka-ce
instanceName = kafka-ce
appInstance = kafka-ce
```

This allows one reusable CUE application definition to produce multiple named
instances, and one application instance to deploy to multiple named clusters.
The model aligns with K0rdent `MultiClusterService` semantics and allows
adapters to emit one ApplicationSet or service object per application instance.
Cluster-centric inventory can be derived when required.

### Removed

- The disconnected single-cluster alpha `targets -> stack instances` model.
- The unused Argo Workflow projection and its nonexistent runner image.
- The old alpha ApplicationSet projection and renderer-specific ApplicationSet
  schema fields.
- Example and task-runner wiring for the removed Argo Workflow projection.

### Migration & Upgrade Instructions

#### Updating MXC Examples (`examples/cluster-*`)

1. **Update schema references**:
   - Replace `schema.#AppCore` with `schema.#App` in your application definition files (e.g. `examples/cluster-standalone/apps.cue`).
   - If importing `#ClusterConfig`, update to `schema.#Cluster`.
   *(Note: Existing `#AppCore` and `#ClusterConfig` references remain valid through compatibility aliases)*.

2. **Migrate `context` to `values`**:
   - In application and cluster overrides, prefer using `values:` instead of `context:`.
   - Both keys are supported during evaluation; `context` automatically feeds `values`.

3. **Verify compilation**:
   ```bash
   cd examples/cluster-homelab
   cue export -e "cluster" --out yaml
   cue export -e "adapters.catalog.services" --out yaml
   ```

#### Updating `cluster-home-mxc` & Target Cluster Workspaces

1. **Adopt Composed Cluster Schema**:
   In `cluster-home-mxc/cluster.cue` (or `vars-env.cue`):
   ```cue
   package cluster

   import (
     schema "github.com/epcim/mxc/schema:schema"
   )

   // Compose only the required facets:
   cluster: schema.#Cluster &
     schema.#WithKube &
     schema.#WithNetwork &
     schema.#WithApps & {
     clusterName: "home"
     environment: "production"
     kube: {
       type: "talos"
       storage: default: "longhorn"
       ingress: class:   "traefik"
     }
     network: {
       domain: "home.internal"
       vips: k8s_api: address: "192.168.1.10"
     }
   }
   ```

2. **Choose Workload Schemas (`#AppMxc` vs `#App`)**:
   - For standard container applications (with `image`, `ports`, `expose`, `storage`):
     ```cue
     import schema "github.com/epcim/mxc/schema:schema"

     vaultwarden: schema.#AppMxc & {
       appName: "vaultwarden"
       adapter: "kluctl"
       image: repository: "vaultwarden/server"
       ports: http: port: 80
       expose: http: target: "ingress"
     }
     ```
   - For native Helm charts / operators (with raw `values` and custom chart structures):
     ```cue
     traefik: schema.#App & {
       appName: "traefik"
       adapter: "kluctl"
       values: {
         deployment: replicas: 2
       }
     }
     ```

3. **Custom Adapter Wrapping (if adding downstream traits or extensions)**:
   If `cluster-home-mxc` defines custom traits (e.g. `gpu`, `monitoring`), wrap the adapter cleanly without modifying core mxc:
   ```cue
   #HomeAppAdapter: {
     in:  schema.#AppMxc
     out: kluctl.#AppAdapter & { spec: in }
     
     // Append downstream custom manifests/overlays
     if in.gpu != _|_ {
       out: output: overlays: gpu_driver: in.gpu
     }
   }
   ```

#### Updating `mxc-library` (Downstream Stacks)

1. **Update stack definitions (`stacks/**`)**:
   - Change struct signatures from `S=schema.#AppCore & { ... }` to `S=schema.#App & { ... }`.
   - Update scoped sizing/flavor blocks to define `values:`:
     ```cue
     // Before
     _flavor: {
       small: { context: controller_resources: limits: { cpu: "1", memory: "512Mi" } }
     }
     
     // After (recommended)
     _flavor: {
       small: { values: controller_resources: limits: { cpu: "1", memory: "512Mi" } }
     }
     ```
   - Update schema constraint annotations: `valuesSchema: string` (or URL/anchor reference).

2. **Vendor / Dependency Sync**:
   - Update vendir or CUE module dependency tracking `github.com/epcim/mxc` to include the `module/` layout.
   - Run `cue vet ./...` across `mxc-library` to ensure clean unification against `#App`.

#### Adopting the Generic `mxc.just` in Downstream & Follow-Up Projects

Follow-up repositories and downstream projects using MXC can integrate the standardized 4-stage lifecycle pipeline with the following steps:

1. **Import `mxc.just` in Root Justfile**:
   ```just
   # In root Justfile
   set shell := ["bash", "-cu"]
   set export := true
   set positional-arguments

   # Import mxc task module
   mod? mxc 'mxc/mxc.just'
   ```

2. **Configure Environment Defaults**:
   - Set the default cluster target name via environment variable `MXC_TARGET` (or `TARGET`):
     ```bash
     export MXC_TARGET="cluster-prod-mxc"
     ```
   - Alternatively, pass explicit target flags to any command:
     ```bash
     just mxc::build -d cluster-prod-mxc -t app-name
     ```

3. **Standard 4-Stage Lifecycle Invocations**:
   ```bash
   # Stage 1: Export parameters (full vars.yml or single app YAML to stdout)
   just mxc::export                        # Export full target parameters to vars.yml
   just mxc::export -t vaultwarden         # Inspect single application specification
   just mxc::export -e "adapters.catalog"  # Evaluate specific CUE expression

   # Stage 2: Build offline manifests into .build/
   just mxc::build                         # Render all manifests offline
   just mxc::build -t vaultwarden          # Render manifests for single application

   # Stage 3: Preview changes against live cluster
   just mxc::diff -t vaultwarden --dry-run # Preview diff for application

   # Stage 4: Run / apply manifests to cluster
   just mxc::run -t vaultwarden --dry-run  # Dry-run deployment
   just mxc::run -t vaultwarden            # Live deployment (with confirmation)
   just mxc::run -t vaultwarden -y         # Non-interactive deployment
   ```

4. **Modular Adapter Dispatch & Custom Adapters**:
   - Top-level verbs (`build`, `diff`, `run`) automatically inspect the application's `adapter` property in CUE (`kluctl`, `kustomize`, `helm`).
   - For single-app builds with `adapter: "kustomize"`, dispatch routes to `build-kustomize`.
   - For single-app builds with `adapter: "helm"`, dispatch routes to `build-helm`.
   - For default multi-app runs, dispatch routes to `build-kluctl`.
   - Downstream projects can invoke modular adapters directly:
     ```bash
     just mxc::build-kluctl cluster-prod-mxc -t vaultwarden
     just mxc::diff-kluctl cluster-prod-mxc -t vaultwarden --dry-run
     just mxc::run-kluctl cluster-prod-mxc -t vaultwarden --dry-run
     ```

5. **Authoring Rules for Downstream Just Recipes**:
   - **Shebang Recipes** (Fish / Bash scripts): Do **not** prefix recipe names with `@`. Just hides shebang script commands by default; adding `@` forces Just to echo the script lines.
   - **Non-Shebang Recipes** (Native Just commands): Prefix recipe names with `@` (e.g., `@deploy:`, `@build-kustomize:`) to suppress command echoing.
   - **Child Invocations**: When calling sibling recipes from within Just, pass `-q` (`just -q mxc::<recipe>`) to ensure clean output.

### Compatibility

- Existing direct application adapter output remains unchanged.
- Backward-compatibility aliases `#AppCore` and `#ClusterConfig` prevent breaking legacy stacks.
- Downstream renderers may continue using their own projections and can adopt
  `#TopologyAlpha` independently.
- Native CUE OCI consumption requires publishing a version of
  `github.com/epcim/mxc`; no OCI version is currently available.

