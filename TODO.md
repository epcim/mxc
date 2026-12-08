# 📝 MXC Project TODOs: Reshaping & Automating the Projection Layer

This document tracks planned architectural refactors, automations, and enhancements designed to reduce maintenance overhead and make the MXC compilation kernel resilient and self-sustaining without frequent updates.

> **Status (2026-11-17):** this tracker is superseded by
> [`AD-028`](../docs/ARCH_DECISIONS.md) (universal `#App` contract, thin dispatch,
> pinned upstream schemas) and [`AD-034`](../docs/ARCH_DECISIONS.md) (`#App` contract
> vocabulary). Parts of Task 1.1/1.2 landed through the engine-block split and
> `kustomize.overlays`; Task 2.3 is deferred by user decision. New work goes to
> AD-028/AD-034, not to this file.
>
> **Pointer (2026-11-24)**: [`AD-048`](../docs/ARCH_DECISIONS.md) — replace the
> `kustomize.overlays` extension key with a typed app-level `resources` field
> (PENDING REVIEW). `kustomize.overlays` becomes a loud export error after the
> migration window.
>
> **Pointer (2026-11-24)**: [`AD-049`](../docs/ARCH_DECISIONS.md) - app-level
> `dependsOn` on `#App` (FUTURE, deferred; helm-controller native
> `spec.dependsOn` for charted apps, `#FluxKustomization.dependsOn` for
> chartless, compile-time resolution + cycle rejection, kluctl gate rejects
> it initially). Implement only on the recorded trigger.
>
> **Pointer (2026-12-08)**: engine-integration PoC results (timoni / KubeVela /
> cuex) landed in [`docs/engine-comparison.md`](docs/engine-comparison.md) and
> [`docs/poc-reports.md`](docs/poc-reports.md); the actionable items are §3
> below and map into [`docs/fix-phase-prompt.md`](docs/fix-phase-prompt.md)
> (item 1.9, Phase 6). Independent re-verification handoff:
> [`docs/second-pass-prompt.md`](docs/second-pass-prompt.md).

---

## 🚀 The Core Challenge: High-Frequency Projection Updates

Currently, [`mxc/module/adapters/kluctl/projection.cue`](module/adapters/kluctl/projection.cue) and its child adapters translate abstract workload specifications (`#AppCore`) to target physical charts (like `bjw-s app-template`) using **explicit, hardcoded key-by-key mappings**.

*   **Symptoms**: Adding a new workload capability (e.g., custom annotator, new PVC structure, additional sidecars, or volume mount parameters) requires editing the central `projection.cue` files.
*   **The Goal**: Establish a robust, self-sustaining compiler design where **the adapter layer works without requiring updates for routine configuration adjustments or new app fields**.

---

## 🎯 1. Architectural Reshaping TODOs

### ⬜ Task 1.1: Transition to "Closed Core, Open Seams" Pattern
*   **Concept**: Stop mapping every specific workload property (like `reloader` or `restart`) in the core compiler. Instead, represent workload intents as standard, metadata-annotated metadata blocks, and use a generic, dynamic mapper that maps attributes based on a unified target API structure.
*   **Action Items**:
    1.  Redefine `#AppCore` to utilize generic, recursive pass-through blocks (e.g. `spec`, `metadata`, `values`) that adapters can project dynamically using structural loops rather than explicit variable checks.
    2.  Adopt CUE's list-comprehension iteration to map entire key-value namespaces directly onto the target chart context.

### ⬜ Task 1.2: Decoupled Multi-Cluster Overlay Slices
*   **Concept**: Decouple deployment-specific overlays (like network policies or custom PVC bindings) from the global parameter flattener.
*   **Action Items**:
1.  Shift global overlays compilation out of `projection.cue` into independent CUE overlay generators matching the "Subscriber & Validator" pattern.
2.  Allow apps to declare local, self-contained overlay payloads that are projected directly into output directories, removing the global `overlays` unification bottleneck.

### ⬜ Task 1.3: 2-Week Phased Deprecation Schedule (Target: 2026-09-01)
*   **Concept**: Execute the 3-step phased deprecation roadmap across core compiler schemas, downstream stacks (`mxc-library`), and cluster GitOps targets within a strict 2-week migration window.
*   **3-Step Phased Deprecation Protocol**:
    1.  **Step 1 (Days 1–3, Current): Dual-Representation & Auto-Derivation**:
        - Retain legacy aliases/keys with under-the-hood auto-derivation from the new source of truth.
        - Mark legacy properties with `// TODO: Deprecate by 2026-09-01`.
    2.  **Step 2 (Days 4–10, Week 1): Downstream Migration & Warning Phase**:
        - Migrate all downstream consumers (`mxc-library` stacks, `cluster-home-mxc`, CI/CD workflows) to the new interfaces.
        - Add non-fatal deprecation warnings in compiler export tasks for deprecated fields.
    3.  **Step 3 (Days 11–14, Week 2): Canonical Cutover & Schema Cleanup**:
        - Safely remove auto-derivation bridges, aliases, and deprecated fields from the core schemas.
        - Enforce strict `close()` constraints on clean primitives.

*   **Active Deprecation Targets & Milestones**:

    | Target | Legacy Interface | New Standard | Week 1: Migration (Due Day 7) | Week 2: Cleanup (Due Day 14) |
    |---|---|---|---|---|
    | **1. Export Key** | `mxc_vars` | `adapters.kluctl.output` | Migrate cluster `vars-env.cue` & CI to `adapters.<target>.output` | Remove `mxc_vars` alias; default export to adapter output |
    | **2. Workload Platform Escape Hatches** | Root `kustomize`, `k0rdent`, `helmChart` on `#App` | `platform.k8s.kustomize`, `platform.k0rdent`, `platform.k8s.helmChart` | Migrate `mxc-library` stacks to `platform: { k8s: { ... } }` | Remove root-level bridge from `#App` |
    | **3. Core App Contract Naming** | `#AppCore`, `#AppSimple` | `#App` (minimal) & `#App` (container facet) | Update all library stack definitions to `#App` / `#App` | Remove `#AppCore` backward-compatibility alias |
    | **4. OCI Artifact Identifiers** | `core`, `library` | `mxc`, `mxc-library` | Update all external CI workflows & documentation | Remove `core`/`library` aliases from `mxc.just` |
    | **5. Legacy Facet Imports** | `schema/mxc_k8s`, `schema/mxc_platform` | `schema/mxc` (`package mxc`) | Audit and migrate external imports to `schema/mxc` | Seal `schema/mxc` package layout |

---

## 🤖 2. Automation & Generative Tooling TODOs

### ⬜ Task 2.1: Automated Translation Generation (Code-Gen)
*   **Concept**: Avoid writing manual CUE projection logic. Instead, run code-generation scripts that reflect downstream JSON schemas or Helm chart values definitions to auto-generate mapping layers.
*   **Action Items**:
    1.  Build a Python/Go CLI tool (integrated as a `just` task, e.g., `just mxc::codegen-adapter`) that ingests a target Helm values schema and outputs a complete, type-safe CUE projection file.
    2.  Establish version-controlled schemas of major downstream templates (`bjw-s` v4, v5, etc.) and auto-swap the corresponding mapping adapter.

### ⬜ Task 2.1b: Validate the README's CUE examples
*   **Concept**: the snippets in `README.md` are documentation, so nothing compiles them, and
    three of them had drifted from the schema by the time anyone looked: an `adapter:` field
    that no longer exists, an undefined `#ValuesSchema`, and a projection loop that read
    `cluster` where it needed `P.cluster`. All three passed review because CUE fragments are
    valid on their own.
*   **Action Items**:
    1.  A recipe (e.g. `just mxc::test::readme`) that extracts every ```cue block, wraps each
        in a package, and runs `cue vet -c`, with one explicit exclusion list for blocks that
        are illustrative (private registry imports) or intentionally invalid (the typo
        demonstration).
    2.  Run it in `mxc::test::all`, so a schema rename fails the same way a broken projection
        does — at the commit, not six weeks later.

### ⬜ Task 2.2: Post-Rendering KRM Pipelines (Cuestomize Model)
*   **Concept**: Shift enforcement from pre-compilation graph unification to **post-rendering policy checking**.
*   **Action Items**:
    1.  Implement a lightweight CI verification stage using the KRM transformer model to ingest fully rendered YAML manifests and execute policy checking (`cue vet`) downstream.
    2.  This separates the generation concerns (which can use simple pass-throughs) from validation concerns (which can enforce strict constraints on final flat manifests), preventing compilation latency at scale.

### ⬜ Task 2.3b: Document custom projections properly (README example was wrong)
*   **Concept**: the README's "custom projection" snippet shipped broken twice, and nobody
    could tell, because a CUE fragment compiles on its own: it read `cluster.clusterName`
    where the projection value was not bound, and it had no `import` block for `schema` and
    `adp_kustomize`. The corrected form is short and worth one page of its own, not a
    paragraph under an architecture heading.
*   **What the page must contain**:
    1.  The contract pair and why they differ: `#BaseProjection` reads one `#Cluster` (with
        its `apps` inventory); `#BaseAppAdapter` reads one `#App` plus `#ClusterFacet`
        (AD-042 — a per-app adapter must not re-unify the inventory, or export cost grows
        with the app count).
    2.  The canonical loop, complete with imports and the `P=` binding:
        `#MyProjection: P=schema.#BaseProjection & { apps: { for catKey, catApps in
        P.cluster.apps { … } } }`.
    3.  What a custom projection may NOT do: rebuild the cluster value, call adapters that
        own a different plane, or assume a category key exists.
    4.  One working example in `mxc/examples` (so `just mxc::test::all` compiles it), linked
        from the page and from the README snippet.
*   **Status**: open. The README snippet is corrected; the durable documentation is not
    written, and until Task 2.1b lands nothing verifies the page either.

### ⬜ Task 2.3: Local Chart Rendering Diff (Kluctl-Style)
*   **Concept**: render the exported `HelmRelease` charts locally (helm template / `flux build`) so the fully rendered workload manifests (Deployment, Service, Ingress, …) can be `kubectl diff`-ed against the cluster — the same loop Kluctl runs with `helm-rendered.yaml`. Today `mxc::flux-diff` proves the HelmRelease OBJECT matches, not the workload the chart produces (AD-037).
*   **Action Items**:
    1.  Render one app's chart locally from the exported HelmRelease (values, chart ref, postRenderers included).
    2.  `kubectl diff --server-side` the rendered objects per app; wire as `just mxc::flux-render-diff <app>`.
    3.  Decide chart availability offline (registry pull through the network policy) and how templates that read Infisical-delivered secret references are handled (placeholder values, skip-diff list).
*   **Status**: deferred by user decision, 2026-11-17 ("not needed now").

---

## 🧪 3. PoC-Derived Implementation Items (2026-12-08)

*Verdicts from the adversarial PoC pass ([docs/poc-reports.md](docs/poc-reports.md)); each item maps into [`docs/fix-phase-prompt.md`](docs/fix-phase-prompt.md). Independent re-verification of every claim: [`docs/second-pass-prompt.md`](docs/second-pass-prompt.md).*

### 🟨 Task 3.1: timoni plane — bundle emission (PoC A: survives-with-conditions)

*   **Status (2026-12-08): the plane landed.** `module/adapters/timoni/` (bind + projection), the `timoni?` engine block on `#AppIdentity`, and demo fixtures: `demo/cluster-flux` (working `just mxc::export --adapters timoni`, a `timoni bundle vet` round-trip on the emitted fragment, `check.cue` assertions) and `demo/cluster-standalone` (illustrative binding). Remaining from this task: the image-triple enforcement point, the CI gates (`timoni mod vet`, `timoni fmt --diff`), and the optional MXC-canonical module family.

1.  `module/adapters/timoni/` plane per AD-041: emits `bundle.cue` per cluster — one instance per `#App` with a `timoni?` engine block (`name, module, version, values, namespace`), values fully resolved at compile (IPAM, defaults, FQDNs baked in).
2.  **Image-triple rule (P1)**: emit the full repository+tag+digest, or leave images to module defaults — tag-only overrides silently pair with the module's stale static digest (PoC evidence: `nginx:1.41.0@sha256:<stale>`).
3.  CI gates: `timoni mod vet` (a bad module name passes bundle-vet but fails build) and `timoni fmt --diff` on emitted bundles.
4.  Dev mode `file://` local modules; published mode `oci://` + version+digest — never floating refs.
*   **Effort**: plane small; an MXC-canonical module family (app-template equivalent with ingress/PVC/env/probes) is the medium, optional follow-up.

### ⬜ Task 3.2: warm Go evaluator for the adapter layer (PoC B: mechanism confirmed)
1.  The Phase-6 Go adapter evaluates the existing projection CUE in one persistent process — **plain cue-go only** (PoC-proven on a real MXC package: load once ~121 ms, then µs–ms per expression vs 0.15–0.3 s per fresh CLI process).
2.  cuex (`kubevela/pkg`) only where provider side-effects are needed (data-plane reads: NetBox, cluster state) — budget the import: ~398 modules, replace-block replication mandatory, cue pinned 0.14.1, ~12.6 ms per provider call (coarse-grained use only).
3.  Scale confirmation on a real cluster closure remains open — second-pass prompt, mission §1.

### ⬜ Task 3.3: bridge-free export views + exporter revival (PoC C: refuted-as-stated → fix-phase item 1.9)
1.  Restructure `#AppIdentity`'s `context`/`contextSchema` bridge comprehensions behind a projection so `#App`/`#Cluster`/`#Defaults` become OpenAPI-exportable (hard-blocked today, identically on cue 0.17 and 0.18); the same bridge-free view feeds the KubeVela definition factory — one restructure, two consumers.
2.  Recreate the missing exporter recipe (`schema-export`-class — the committed `docs/generated-schema` files are orphans of a removed recipe) and wire it per definition in CI.
3.  Bump the exporter toolchain to cue ≥ 0.18 (`#Network`-class definitions export faithfully there; hollow on 0.17).
