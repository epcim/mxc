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
