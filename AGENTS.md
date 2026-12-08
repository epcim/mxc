# MXC Configuration Architecture

This document defines the platform design and integration workflows for **Model-X Configuration (MXC)**, specifically details the **Hybrid Schema Approach** for supporting advanced declarative platform engines like **Mirantis K0rdent (cAPI)** and native upstream **Kustomize** schemas.

---

## 🚀 Welcome, Agent! (Operational Guide)

This repository uses **MXC (Model-X Configuration)** as a type-safe, lightweight, and offline parameters compiler sitting upstream of **Kluctl**. MXC is not a configuration management system and does not replace Crossplane or any CM/IaC tool: an application deployment is never just the application — it spans adjacent platform resources (cloud load balancers, databases, DNS) and app-native config files, all cross-referencing the same IPAM, subnets, and domains — and MXC's sole job is compiling that cross-referenced parameter graph into validated inputs for existing deployment engines.

**What MXC is — and is not (30 seconds):** MXC **is** a parameters compiler that releases **each application as an OCI package** — values are written in **each tool's own upstream schema** (e.g. a native `fluxcd:` block, a chart's own `values` schema), and MXC fills in the **boilerplate defaults** that the cluster/location level then extends; released packages are fetchable, extendable, and overridable by other users the same way. MXC **is not** a configuration management system, a Crossplane replacement, a new dialect, or an engine lock-in: ArgoCD↔Flux CD, Terraform↔any IaC — swapping engines never rewrites app definitions.

**The flow you operate:**
1. **Vendor upstream schemas** (CRDs, chart `values.schema.json`, JSON Schema) so values validate in CUE (`schema-fetch-*` tasks).
2. **Start from the basic `#App` schema** — or refine your own.
3. **Assign app schemas as named instances** into `#Location` / `#Cluster` layouts — multi-location, multi-cluster, values cascade down to each app.
4. **Generate the artifacts**: Terraform variables, Kluctl deployment files, AWS resources, Flux CD resources, ArgoCD resources.

Before editing any configuration file or writing any CUE schemas, you **MUST** read and understand these operational rules and layouts.

### 📁 Layout Boundaries & Root Hygiene
All MXC configurations are self-contained inside the workspace directory:

```text
mxc (as repo)
+-- cue.mod/
│   +-- registry.cue           # OCI module registry mappings (CUE_REGISTRY)
+-- module/                    # Publishable github.com/epcim/mxc module
│   +-- cue.mod/
│   +-- schema/                # Central, tool-agnostic validation rules
│   +-- adapters/              # Platform output adapters
│
+-- examples/                  # Tested, runnable cluster configurations
│   +-- cluster-standalone/    # Zero-dependency, self-contained reference
│   +-- cluster-homelab/       # Microk8s/kwok reference
│
+-- mxc.just                   # Self-contained task-runner module
```

> [!IMPORTANT]
> **Strict Root CUE Hygiene**: NEVER place loose `.cue` files in the repository root (`mxc/`).
> Because CUE's package loader evaluates all `.cue` files in a directory as package sources, an unpackaged file at the root breaks directory-level evaluation (`cue -C . ...`) with `build constraints exclude all CUE files in .: no package name`.
> Tool or registry configuration files must live under `cue.mod/` (e.g. `cue.mod/registry.cue`) or `.config/cue/`, or use a leading underscore `_` to be ignored by package discovery.

### ⚡ Key Commands
Never run raw shell hacks. Always use the nested, parameterizable `just` task namespace:

```bash
# Validation:
just mxc::validate [TARGET]           # Validates all schemas & values; falls back to demo/cluster-standalone if TARGET is '.'
just mxc::test-alpha                  # Validates module schema compilation, tests, and alpha topology fixtures

# 4-Stage Lifecycle Pipeline:
just mxc::export [TARGET] [-t TAG]    # Stage 1: Compiles model parameters into vars.yml (or stdout)
just mxc::build [TARGET] [-t TAG]     # Stage 2: Renders manifests offline into .build/
just mxc::diff [TARGET] [-t TAG]      # Stage 3: Previews manifest differences against cluster
just mxc::run [TARGET] [-t TAG]       # Stage 4: Executes manifests against target cluster

# Execution Aliases:
just mxc::apply [TARGET] [-t TAG]     # Alternative/legacy execution alias (calls `run`)
just mxc::deploy [TARGET] [-t TAG]    # Convenience alias (calls `run`)

# Inspection & Catalog:
just mxc::show [TARGET] [-t TAG]      # Displays rendered manifests from .build/ (supports `bat` / `cat`)
just mxc::show -l                     # Lists all rendered manifest files in .build/
just mxc::list [TARGET]               # Lists active services in the cluster
just mxc::list-services [TARGET]      # Lists service names and resolved DNS/FQDN endpoints
just mxc::show-catalog [TARGET]       # Exports the complete flat services catalog to stdout

# Editor Schema Export:
just mxc::schema-export               # Generates JSON Schemas for IDE autocompletion
```

#### Deterministic output (locale-pinned sorting)

Any recipe output that is sorted or diffed across workstations must be
locale-independent: every shell `sort` in a recipe pipeline runs as
`LC_ALL=C sort` (jq-internal sorts are already code-point and fine). Failure
signature when forgotten: the flux aggregator
(`.mxc/flux/apps/kustomization.yaml`) silently reorders after a pull between
machines — glibc/BSD UTF-8 collation ignores `-`/`/` at primary strength,
byte collation does not, so `env-monitor` vs `env-monitor-loki` and `gitops`
vs `gitops-ui` swap positions (observed 2026-11-24, fixed the same day).
List order is cosmetic to kustomize; the damage is git churn, not deployment.

#### Flexible Workload & Tag Targeting
Lifecycle commands (`build`, `diff`, `run`, `apply`, `show`) support auto-detected app targeting:
* `just mxc::diff cluster.apps.silo --dry-run` ➔ Auto-extracts tag `silo`
* `just mxc::diff apps.silo --dry-run` ➔ Auto-extracts tag `silo`
* `just mxc::diff silo --dry-run` ➔ Auto-extracts tag `silo`
* `just mxc::diff -t silo --dry-run` ➔ Uses explicit tag flag `-t`

#### Repository vs. Target Cluster Validation
* **Framework Validation (`just mxc::validate`)**: When executed with default `TARGET=.`, the test runner verifies core schema compilation, executes Docker Compose tests, and verifies parameters compilation & export against `demo/cluster-standalone` without polluting the repository root with deployment files.
* **Target Cluster Validation (`just mxc::validate <TARGET>`)**: When pointing to an environment or cluster directory (e.g. `just mxc::validate demo/cluster-homelab` or `just mxc::validate ../cluster-home-mxc`), validates schemas and compiles `vars.yml` for that specific target.

---

## 🎨 Core Vision: The Hybrid Schema Model

The core philosophy of MXC is to decouple **Developer Intent** (logical app specification) from **Platform Provider Realities** (physical cluster representations like Kluctl, Helm, or K0rdent).

To support highly complex configurations without over-abstracting or losing feature-fidelity, MXC uses a **Hybrid Schema Architecture**:

1. **Intent-Based by Default**: Standard properties (images, ports, storage, exposures) are modeled as abstract, validated CUE fields.
2. **Upstream Direct Schemas**: Platform-specific substructures are integrated by embedding raw, versioned upstream schemas directly inside CUE (e.g., `#Kustomization` matching Kustomize specs).
3. **Escape-Hatch Objects**: Unstructured or emerging Custom Resource specs (like K0rdent `MultiClusterService`) are mapped as optional pass-through nodes (`k0rdent`), allowing direct, zero-loss configuration matching the provider API.

---

## 🛠️ Schema Implementations

### 1. Upstream Kustomize Schema Integration (`schema.#Kustomization`)
Instead of maintaining a custom, brittle mapping for Kustomize fields, the MXC schema includes `#Kustomization` in `mxc/module/schema/kustomize.cue`. This maps precisely to upstream Kubernetes structures, allowing operators to leverage **JSON Patches** and standard resource inclusion natively inside CUE.

```cue
#Kustomization: {
	apiVersion?: string
	kind?:       "Kustomization" | string
	namespace?:  string
	resources?: [...string]
	patches?: [...#Patch]
	images?: [...#Image]
	labels?: [...#Label]
}
```

### Extra manifest documents on an app (`kustomize.overlays`)

A charted app attaches custom documents — CRs such as `IngressRouteTCP`,
raw objects such as `KluctlDeployment` or RBAC — through
`kustomize: overlays: [ {…doc…} ]`: a **LIST**. The flux adapter embeds
them after the HelmRelease (`_kust.overlays` in
`module/adapters/flux/projection.cue`); the kluctl plane writes them to
the per-app `overlays/mxc-overlays.yaml`. The **top-level** app field
`overlays` is a MAP-typed stack/template surface (`overlays?: [string]: _`
in `module/schema/adapter.cue`) — a list there fails export with
`conflicting values [] and {[string]:_}`. The upstream kustomization
schema does not know the `kustomize.overlays` key (open struct,
convention only — zero occurrences in the external schema). AD-048
(PENDING REVIEW, parent `docs/ARCH_DECISIONS.md`) replaces it with a
typed app-level `resources` field and turns `kustomize.overlays` into a
loud export error after the migration window.

### 2. Mirantis K0rdent cAPI Integration (`k0rdent`)
The `#AppCore` schema has been extended with an optional `k0rdent` config block. This allows declarative multi-cluster service targeting, template selection, and direct postgres/mysql/redis backing bindings to pass natively through the parameters compiler.

```cue
k0rdent?: {
	serviceSpec?: {
		[string]: _
	}
	template?: string
	values?: {
		[string]: _
	}
}
```

### 3. Network Configuration Schema (`#Network` ➔ `vars-net.schema.json`)
The network topology, CIDRs, VLANs, and VIP (Virtual IP) pools are strictly governed by the `#Network` facet schema defined in [`mxc/module/schema/mxc/cluster.cue`](module/schema/mxc/cluster.cue). This layout aligns directly with NetBox IPAM export formats, allowing clean synchronization with automated infrastructure registers. Treat the CUE network definitions as **NetBox IPAM data in minimalist, repo-resident form**: NetBox may act as the source for cluster/location networking, and a future adapter direction exports compiled network data back into NetBox (plus derived artifacts: IP/port connection matrices, Backstage catalog entries, diagrams).
*   **Key Fields**: `dns`, `vips`, `vlans`, `lb_pools`, `site`, `location`.
*   **Editor Autocomplete**: Auto-generated into `mxc/docs/generated-schema/vars-net.schema.json` via our schema-exporter to provide instant YAML diagnostics and validations.

### 4. Node Defaults Symmetry & Runtime Domains (`#Defaults` across `#Cluster`, `#Location`, `#App`)
The node-level defaults — runtime details, Kubernetes distribution, global container environments, storage classes, and ingress base-annotations — are modeled by the `#Defaults` primitive defined in [`mxc/module/schema/mxc/defaults.cue`](module/schema/mxc/defaults.cue).

**Layering rule.** `module/schema/` is the BASE package (projection, merge, upstream types). `module/schema/mxc/` is the MODEL package (`#App`, `#Cluster`, `#Defaults`, `#Topology`, `runtimes/`). The base may import the model; the model must NOT import the base package. Consumers import the model directly: `mxc "github.com/epcim/mxc/schema/mxc"` and `mxc.#App`, `mxc.#Cluster`; the base path `github.com/epcim/mxc/schema` carries only base symbols (`#BaseAppAdapter`, `#BaseProjection`, merge, imports, external). The old re-export envelopes were deleted on 2026-11-25 (AD-035 "Layering"): the base path does not re-export model symbols (`schema.#App` does not resolve), and `schema/runtimes` is gone.

The `defaults` key is typed by `#Defaults` symmetrically across all architectural layers (AD-030):
* **`#Cluster.defaults?: #Defaults`**: Configures the runtime constraints and capabilities for a specific compute cluster (e.g. storage classes, ingress controller, distribution).
* **`#Location.defaults?: #Defaults`**: Establishes node defaults and constraints at the site, region, or datacenter level (inherited by nested sub-locations and clusters).
* **`#App.defaults?: #Defaults`**: Specifies workload-level runtime constraints or adapter bindings.

**Uniform merge contract (AD-030)**: a node's `defaults.<domain>` merges into every app in scope, for every domain. The app value wins. Maps fill absent fields. An app list wins; an absent app list takes the default. Unused merged values are acceptable (the Infisical URL ships to all apps, even when an app never reads it). The resolver pre-plane (AD-031) applies the contract, per domain and explicit. No generic recursive walk.

#### Typed Runtime Domains & Profiles:
* **Core Domains**: Defined under [`schema/platforms/`](module/schema/platforms/) (the directory keeps its name, AD-030):
  - `k8s`: Kubernetes runtime (`distribution`, `namespaces`, `storage`, `ingress`, `networkPolicies`).
  - `compose`: Docker Compose runtime constraints.
  - `aws`: AWS cloud settings.
  - `k0rdent`: Mirantis K0rdent service catalog parameters.
* **Consolidated Reference Profiles**:
  - `schema.#DefaultsMxc`: Standard MXC production profile.
  - `schema.#DefaultsMxcLab`: Homelab profile with local-path / Kwok / lab defaults.
* **Migration**: AD-030 is a hard rename with no alias window. Write `mxc.#Cluster & { defaults: mxc.#DefaultsMxcLab & { ... } }` (import `"github.com/epcim/mxc/schema/mxc"`). The deprecated `#WithPlatform` stub stays commented out in `schema/mxc/cluster.cue`.
* **Editor Autocomplete**: Auto-generated into `mxc/docs/generated-schema/vars-k8s.schema.json` to enable automated linting for runtime defaults in `vars-k8s.yml`.

### 5. Workload Classification & The "Everything is a Template" Principle
In MXC, we treat **every deployment as wrapped in an adapter template (scaffolding)**. 

Rather than duplicating common platform-level concerns (like labels, annotations, tags, or namespace bindings) inside each individual application's private, complex Helm values, we enforce them **natively and uniformly** across all applications using Kustomize post-rendering patches.

To categorize how each application's template is processed by our compiler, the `#AppCore` schema defines an explicit, **required** **`deployment`** parameter — there is no implicit default. An app that omits it fails `cue vet`; this is deliberate, because the adapter has no safe universal default. `deployment` is a pure **rendering-adapter selector** — "which engine consumes this app's `context`" — and nothing else; it carries no information about chart shape (see AD-020).

*   **`"kluctl"`**: The primary, most common adapter. Covers three genuinely different chart shapes, disambiguated by `contextSchema`/`helmChart`, never by `deployment` itself: a native upstream Helm chart (e.g. MetalLB, Traefik, Longhorn, Woodpecker, Harbor) via an explicit `helmChart` block; the generic bjw-s app-template chart via `contextSchema: "#app-template"` (no explicit `helmChart` — the adapter synthesizes chart coordinates itself); or a chart-less, raw-manifest app (e.g. `metallb`'s upstream YAML) with neither set, using only `kustomize`/`secrets`.
*   **`"kustomize"`**: Deploys raw, standalone Kustomize manifests (schema-only today, no adapter implementation yet).
*   **`"k0rdent"`**: Deploys as a Mirantis K0rdent service catalog managed custom resource.
*   **`"argocd"`**: **NOT IMPLEMENTED** — dormant until real demand (2026-12-08); the `#Bind` stays for discovery only. Do not extend (see `docs/adapter-selection.md`, `docs/second-pass-prompt.md` §4B).
*   **`"timoni"`** *(added 2026-12-08 — note the `deployment` selector text above is historical; applicability is engine-block owned per AD-041)*: push-based render/apply plane — per-app bundle fragments under `.mxc/timoni/apps/`, unified into one `timoni` bundle; engine block `timoni?: {name, module, version, values, namespace}` on `#AppIdentity`. Image rule: emit the full repository+tag+digest triple, or leave images to module defaults.

**`context` is polymorphic on `contextSchema`, not on `deployment`**: it is not one fixed shape. For the generic bjw-s chart, `context` conforms to `contextSchema: "#app-template"`'s values shape. For a native chart under `"kluctl"`, `context` is that specific upstream chart's own values schema (Traefik's `context` looks nothing like Longhorn's or Harbor's — each is validated against its own chart, referenced via its own `contextSchema` URL once vendored). For a chart-less raw-manifest app, there is no chart values schema at all — `context` is just a free-form parameter list read by an app-specific overlay, similar in spirit to how `secrets` is a free-form `[string]: string` map. This is why native-helm-chart stacks each set their own chart-native ingress/annotation fields directly inside `context` instead of going through the generic `expose.<port>` shape — there is no shared schema across them to centralize against.

`context`'s actual shape is validated per-application, not by `#AppCore` itself — `#AppCore.context` stays a generic `[string]: _` bag on purpose. The real shape contract lives with whichever schema/stack defines that app (an `mxc-library` stack, an app spec living directly in this repo, or a future OCI-packaged stack) and is referenced via `contextSchema` (`#`-prefixed for mxc's own bundled schemas like `"#app-template"`, URL-prefixed for upstream charts not yet vendored) — see AD-020 and the chart-schema vendoring plan in AGENTS-TODO.md.

#### 💡 Dynamic Compiler Detection:
Instead of maintaining a brittle, hardcoded list of application names in our compiler, `mxc/module/adapters/kluctl/projection.cue` dynamically detects the generic bjw-s app-template case by reading `contextSchema` directly (normalizing its `string | [...string]` disjunction via a list-comprehension `if`-guard, not `deployment`):
```cue
let isAppTemplate = len([for s in contextSchemaList if s == "#app-template" {s}]) > 0
```

### 6. The "Subscriber & Validator" Architectural Pattern
To avoid bloating our local CUE schemas with gigantic cloud-provider specifications (e.g., AWS VPC settings, OpenStack compute flavors, Cluster API resources), we follow the **"Subscriber & Validator"** pattern:

1.  **Logical Intent-First**: We only model high-level logical intent in our local CUE schemas (e.g., location name, region code, physical routing domains).
2.  **Native Projection**: Our output adapters project this intent into standard custom resource YAMLs (like `ClusterDeployment`, `Credential`, or `MultiClusterService`).
3.  **Upstream Schema Subscription**: Rather than redefining these fields, we validate our generated outputs directly against the official, unmodified JSON schemas published by the upstream providers (AWS, OpenStack, or Mirantis).

This guarantees zero schema maintenance, zero local bloat, and perfect, 100% compliance with upstream APIs out of the box!

### 7. Multi-Cluster, Multi-Cloud Topology Routing & Sizing Tiering
To support complex multi-cluster, multi-cloud enterprise footprints (e.g. AWS EKS, GCP GKE, and Bare-Metal locations peered across physical subnets/VPCs), MXC decouples **Regional Topology Overrides** from the underlying **Service Code**:

1.  **Sizing Tier Overrides (`flavor`)**: We define global sizing templates (e.g., `flavor: "dev1"`, `flavor: "prod"`) at the schema level (`schema/k8s.cue #FlavorSizingDefaults`). Individual environments inherit these sizing properties natively, overriding only what is necessary (such as setting replicas to `1` in dev environments, or adding temporary tolerations).
2.  **Infrastructure & IPAM Reference Linking**: Instead of hardcoding subnet allocations directly in the application configuration, clusters are configured with logical reference IDs (e.g., location, vlan, or site names). These references are automatically matched against pre-fetched or externally managed network data (such as NetBox caches), allowing the platform to resolve the physical VPC subnets, CIDRs, and routing VIPs dynamically at compilation time.
3.  **Cross-Cloud Virtual Peerings**: By separating the networking layout from the platform layer, MXC allows us to peer clusters across different cloud providers (e.g., connecting an AWS EKS subnet directly to a GCP VPC peering gateway) purely through high-level logical projections, keeping individual cluster parameters thin, readable, and incredibly simple.

### 8. Scoped Sizing Flavors & Self-Contained Merges (S.flavor)
To support multi-tier sizing defaults (e.g. `"nano"`, `"small"`, `"medium"`, `"large"`) without inflating the central parameters compiler with complex, per-app conditional mapping loops, MXC uses a CUE-native, self-contained struct-alias pattern inside each stack definition:

1. **Scoped local `_flavor` presets**: Every application stack defines its own private, isolated `_flavor` map. This maps logical tiers directly into the application's unique, native helm-values (`context`) layout, preventing package-level variable collisions.
2. **Dynamic Self-Unification (`S=schema.#AppCore & { ... _flavor[S.flavor] }`)**: Using CUE's struct-alias pattern `S`, the struct unifies itself dynamically against the resolved `_flavor` block at evaluation time based on the active `#AppCore.flavor` selector.

```cue
#KluctlController: S=schema.#AppCore & {
	_flavor: {
		small:  { context: controller_resources: limits: { cpu: "1", memory: "512Mi" } }
		medium: { context: controller_resources: limits: { cpu: "2", memory: "1Gi" } }
	}
	flavor: string | *"medium"
	
	_flavor[S.flavor]
}
```

This guarantees 100% decoupling: the core parameters compiler remains clean, simple, and thin, while each application library package retains full autonomous authority over how sizing defaults translate to its native configuration structures!

### 9. State Projection, Deterministic Identities, and Embedded Marshaling
When extending MXC or CUE-backed infra domains, follow these default patterns:

1. **Default to direct projection**: MXC should continue compiling straight to deployer-facing outputs unless a separate state document is required as a stable contract for downstream tools that do not evaluate CUE.
2. **Two-pass pipelines require a stated contract**: Introduce an intermediate state file only when multiple consumers need the same normalized projection. Document its purpose and downstream readers.
3. **Deterministic identities beat manual bookkeeping**: For infra domains like `infra/proxmox/`, derive stable MAC addresses or similar host identifiers from canonical names with CUE functions instead of hardcoding per-node values.
4. **Closed inner schemas, open outer seams**: Use `close()` for deeply validated config blocks such as version maps, node parameters, and app internals; keep the top-level composition surface open only where plugin-style extension is intended.
5. **Marshal embedded YAML/JSON from CUE values**: If a resource needs embedded YAML or JSON as a string payload, define that payload as native CUE data and render it with `yaml.Marshal` or `json.Marshal` so syntax stays compiler-validated.
6. **Native CUE File Embedding (`@embed`)**: To load external configuration files (such as `.yml` or `.json` parameters) natively into CUE structs without manual text template wrapping or indentation alignment, declare a private field `@embed` and unmarshal it with `yaml.Unmarshal`:
   ```cue
   import "encoding/yaml"
   _config: string @embed(file="path/to/config.yml")
   context: yaml.Unmarshal(_config)
   ```

### 10. Adapter Naming and Alpha Deployment Semantics
Use adapter directories to express the deployment target, and use filenames or definitions to express the input contract.

1. Prefer target-oriented adapter namespaces such as `mxc/module/adapters/argocd/`.
2. Inside those directories, use source-explicit names like `from-cluster.cue`, `from-stack.cue`, or `from-topology.cue` instead of encoding both source and target in the directory name.
3. Keep orchestration semantics such as `dependsOn`, stack grouping, instance binding, and topology in an alpha deployment schema surface like `mxc/module/schema/alpha/deploy.cue`, not in `mxc/module/schema/apps.cue`.
4. Use explicit alpha-stage schema names such as `#DeployAlpha` and `#TopologyAlpha`. Their final shape may later align more closely with Cluster API, K0rdent, or another controller-facing contract.
5. Use global `mxc::oci-*` commands as stable wrappers that dispatch to artifact-specific publish/package tasks.
6. **Independence of Core Adapters (`mxc-library` vs `mxc` standalone)**: The core CUE compilation model and base adapters (`kluctl`, `helm/app-template`, and `kustomize`) must be fully self-contained inside the `mxc/` module/directory.
   - Simple, standalone cluster configurations (e.g., `mxc` + `cluster-home-mxc`) must be able to compile, validate, and render successfully **completely without** the `mxc-library` repository.
   - Base adapters inside `mxc/module/adapters/` (such as `mxc/module/adapters/kluctl/`, `mxc/module/adapters/helm/app-template/`, and `mxc/module/adapters/kustomize/`) handle the core generic projections (PVC overlays, rollout restart cronjobs, base network policies).
   - Only advanced production-grade, application-specific, or multi-tenant deployments that depend on the `mxc-library` stack features expect to use or reference `mxc-library/adapters`.
   - **Self-Contained OCI Portability**: To support publishing and fetching `mxc` and `mxc-library` as separate, independent OCI artifacts in the future, **do NOT use filesystem symbolic links or relative parent path traversals (`../`)** for static template files (such as `.yml` / `.yaml` descriptors). Each package must maintain physical copies of its local static assets, while resolving all active compiler schemas and logical transformations cleanly through standard, OCI-compatible CUE module namespace imports (`github.com/epcim/mxc/...`).

---


## 📝 Real-World Examples

The following examples have been implemented inside `/cluster-home-mxc/vars-env.cue` and compiled into the flat `vars.yml` for Kluctl.

### Example A: `hajimari` (Kustomize JSON Schema Patching)
Demostrates how a developer defines a logical application, and uses our Kustomize schema to apply an inline JSON `replace` patch forcing a read-only root filesystem:

```cue
hajimari: {
	appName: "hajimari"
	image: {
		repository: "hajimari/hajimari"
		tag:        "latest"
	}
	ports: http: port: 80
	expose: http: target: "ingress"
	kustomize: {
		namespace: "home"
		labels: [{ pairs: app: "hajimari" }]
		
		// Upstream JSON Patching Schema in action!
		patches: [{
			target: {
				kind: "Deployment"
				name: "hajimari"
			}
			patch: """
				- op: replace
				  path: /spec/template/spec/containers/0/securityContext/readOnlyRootFilesystem
				  value: true
				"""
		}]
	}
}
```

### Example B: `n8n` (Mirantis K0rdent MultiClusterService Integration)
Demonstrates deploying `n8n` utilizing an abstract application declaration coupled with K0rdent template parameters and multi-cluster routing specs:

```cue
n8n: {
	appName: "n8n"
	image: {
		repository: "docker.n8n.io/n8nio/n8n"
		tag:        "latest"
	}
	ports: http: port: 5678
	expose: http: target: "ingress"
	
	// K0rdent Escape Hatch in action!
	k0rdent: {
		template: "n8n-standard"
		values: {
			database: {
				type: "postgres"
				host: "postgres-svc"
			}
		}
		serviceSpec: {
			serviceName: "n8n"
			deployment:  "multicluster"
		}
	}
}
```

---

## 📥 Schema Acquisition & Storage Workflows

To expand validation coverage for additional platforms, third-party manifests, or custom CRD controllers, use these commands to acquire and store CUE schemas inside `/mxc/module/schema/`:

### 1. Standard Specs (SchemaStore)
Use CUE's `jsonschema` engine to fetch and compile standard formats (e.g. Kustomize):
```bash
cue import -p schema -f -o mxc/module/schema/kustomize.cue jsonschema: https://raw.githubusercontent.com/SchemaStore/schemastore/master/src/schemas/json/kustomization.json
```

### 2. Platform CRDs (NetBird, Traefik, Velero)
To import schemas derived from Kubernetes CRDs:
1. Use the root `/schema/Justfile` task (e.g. `just schema-fetch-netbird`) to fetch the CRDs and generate raw JSON schemas under `/schema/`.
2. Run `cue import` with path-labeling to wrap them under a named CUE definition and strip the duplicate package headers:
   ```bash
    # Example: Import NetBird Routing Peer CRD schema into mxc/module/schema/netbird.cue
    cue import -p schema -f -o - -l '"#NBRoutingPeer"' jsonschema: schema/netbird.io/nbroutingpeer.schema.json \
      | sed 's/"#NBRoutingPeer":/#NBRoutingPeer:/' \
      | grep -v "^package schema" >> mxc/module/schema/netbird.cue
    ```

### 3. Native JSON Schema Exporting (`just mxc::schema-export`)
To make standard editors (VSCode, Neovim, etc.) recognize and validate compiled output files and variables natively without a CUE LSP, you can run CUE's OpenAPI/JSON Schema exporter:
```bash
just mxc::schema-export
```
This task automatically evaluates our custom schemas at the package level inside the `mxc/` context directory and dumps them directly as standard Draft-07/2020-12 JSON Schema definitions under `mxc/module/schema/`:
*   `#Network` ➔ [`mxc/docs/generated-schema/vars-net.schema.json`](docs/generated-schema/vars-net.schema.json)
*   `#KubeSpec` ➔ [`mxc/docs/generated-schema/vars-k8s.schema.json`](docs/generated-schema/vars-k8s.schema.json)
*   `#ClusterConfig` ➔ [`mxc/docs/generated-schema/mxc-cluster.schema.json`](docs/generated-schema/mxc-cluster.schema.json) (useful for full autocompletion on static variables or outputs)

### ⚠️ Syntactic Constraint
* **Package Import Placement**: Any generated CUE file containing internal imports (like `import "strings"`) **MUST** declare them strictly at the top of the file directly after the `package schema` header. CUE will fail compilation if imports are declared inline or mid-file.

---

## 🔌 The Adapter Pattern: `template/kluctl` vs. `adapter/kluctl`

Consistent with our architectural decisions (specifically **AD-003: Render Adapter Pattern**), we maintain a strict conceptual split:
*   **The Compiler Namespace (`mxc/`)**: Evaluates logical intent, verifies schemas, and flattens parameters.
*   **The Adapters**: Bridge logical output schemas into concrete deployer formats (like Helm, Kluctl, or Kustomize).

### File Path Naming Convention
Currently, these adapter definitions reside in `template/kluctl/` inside the repository. However, because their semantic function is purely to **adapt** logical declarations into physical deployable models, they are structurally **Adapters**, not generic templates.

*   **Current State**: Retained as `../mxc/template/kluctl` in Kluctl deployment configurations to avoid breaking historical references prematurely.
*   **Future Vision**: As the layout stabilizes, we plan to move these files to an explicit adapter structure (e.g., `templates/adapter/kluctl` or `mxc/adapter/kluctl`). This will explicitly denote their functional behavior as translator layers.

---

## 🔐 Secrets Resolution Strategy & Future-Proofing

### Provider-Neutral MXC Contract

To maintain security and compiler decoupling:
* **Secret content belongs to the application contract**: Workload stacks declare typed fields under `secrets:` (for example `secrets: admin: {username: string, password: string}`). The fields describe the credential data required by the app.
* **The contract is provider-neutral**: Do not put Flux, SOPS, ESO, CSI, Kubernetes Secret names, vault paths, secret object names, or mount details inside reusable application secret schemas. These are delivery bindings owned by the selected platform/runtime adapter.
* **Separate references from content**: A runtime may map contract fields to a native Helm `existingSecret` value, Kubernetes `SecretKeyRef`, ESO-managed Secret, or CSI-mounted file. Put such values in adapter-specific config or environment integration, not in the application content contract.
* **Zero plaintext leakage**: CUE definitions and exported workload metadata MUST NOT contain plaintext passwords or tokens. A deployment pipeline may carry secret references or securely sourced values only at the runtime boundary.
* **Provider capability is node configuration**: `defaults.k8s.secrets.provider` declares which delivery integrations are available. It does not change the application contract and is not an encryption setting.

SOPS is an at-rest encryption format, not an application secret provider. Flux Kustomize-controller decryption is one runtime-specific way to materialize encrypted Kubernetes Secret resources. ESO, CSI, or another supported adapter may satisfy the same application contract without changing the workload stack.

### Legacy Kluctl Binding: Jinja Placeholders
For existing Kluctl deployments only, secret parameters may cross the adapter boundary as Jinja placeholders (e.g. `'{{ secrets.infra.notifications.pass }}'`):
1.  **Security**: Kept safe via SOPS-encrypted files (`vars-sec.yml`).
2.  **Runtime Handoff**: Kluctl decrypts the secrets locally and uses Jinja to replace placeholders natively at apply-time.
3.  **Scope**: This is a Kluctl adapter technique only. Do not use Jinja placeholders as the reusable application's secret contract or as a default field value for new provider-neutral schemas.

### Typed Contract and Legacy Kluctl Binding
Declare required or optional credential content in the reusable stack's `secrets` contract. Keep delivery references in the platform/runtime layer. For a legacy Kluctl deployment, Jinja placeholders may bind an environment value at the Kluctl boundary, either inline for a single use or from the contract when the field is shared or overridden per instance. Do not use Jinja placeholders as CUE contract defaults.

### 🛡️ Legacy Kluctl Secret Scope Isolation & the Flat App Namespace

To resolve variable-shadowing conflicts inside the deployment runtime (Kluctl/Jinja) while maintaining secure, category-independent models:

1.  **The Shadowing Conflict**: When CUE-compiled targets are merged using the pattern `- values: {{ apps.<appName> | to_json }}`, the app's declared `secrets` map (under `#AppCore.secrets` schema) shadows the global, decrypted `secrets` dictionary. This causes any nested Jinja reference (like `{{ secrets.media.silo.secretKey }}`) to crash with an `UndefinedError`.
2.  **Least-Privilege Isolation**: Instead of passing the entire global `secrets` scope to all sub-deployments, we restrict the passed scope to **only** the nested parameters that the app actually references. Apps requiring no Jinja-templated secret parameters (like `cert-manager` or `authelia`) receive **no** secrets scope block.
3.  **The Flat Application Namespace Rule**: To keep application stacks inside `mxc-library` reusable, clean, and category-independent, app-specific secret contracts must be authored using flat app-level paths:
    ```cue
    // mxc-library/stacks/media/silo.cue
    secrets: {
        secretKey: string
    }
    ```
4.  **Target Mapping / Bridge**: In `deployment.yml`, we bridge the legacy categorized secret values (stored in `vars-sec.yml` under `secrets.media.silo`) straight into the flat namespace the app expects:
    ```yaml
    # cluster-home-mxc/deployment.yml
    - path: ../mxc-library/adapters/kluctl
      tags: [media, silo]
      vars:
        - values: {{ apps.silo | to_json }}
        - values:
            secrets:
              silo: {{ secrets.media.silo | to_json }}
    ```
    This elegant pattern ensures complete isolation, prevents shadowing conflicts, and keeps legacy files pristine!

### Runtime Secret Delivery Choices
Secret delivery is a runtime binding of the provider-neutral app contract. An adapter may resolve a field from an ESO store, mount it through CSI, reference a Kubernetes Secret, or use another supported platform capability. SOPS may encrypt a Kubernetes resource at rest; it does not change the application contract. The CUE compiler does not decrypt secrets.

---

## 📖 Reference Architecture & Inspiration (Cuestomize / KRM)

For future roadmap expansion, pipeline enhancements, and CUE schema design patterns, we reference Workday's Cuestomize project:

*   **Documentation & Book**: [https://workday.github.io/cuestomize/00_cuestomize.html](https://workday.github.io/cuestomize/00_cuestomize.html)
*   **Source Code**: [https://github.com/workday/cuestomize](https://github.com/workday/cuestomize)

### 💡 Core Architectural Concepts
- **KRM Pipeline Integration**: Cuestomize acts as a Kustomize KRM transformer. It ingests intermediate generated YAML manifests, feeds them as input data into a CUE model, evaluates constraints, and outputs mutated YAML back into the pipeline.
- **When to Leverage**: While **Kluctl** is our primary deployment and orchestration engine (due to native Helm support and SOPS secrets handling), Cuestomize represents the industry gold standard for **post-rendering policy checking** (running automated `cue vet` audits on final YAML files before applying to live clusters).

---

## 🚀 Future Roadmap: Code Generation to cAPI CRDs

As the platform matures:
1. **Direct CRD Export**: A dedicated MXC CUE adapter (`adapters.k0rdent.output`) can be registered to project CUE specs directly into standard `MultiClusterService` Custom Resource YAMLs:
   ```bash
   cue export ./cluster-home-mxc/ -e 'adapters.k0rdent.output' --out yaml > mcs-manifest.yaml
   ```
2. **K0rdent API Application**: Instead of compiling for Kluctl, `just mxc::apply` will be able to apply generated CRD specs directly to the Mirantis K0rdent Catalog controller API.

---

## 🏗️ Multiple Ways to Execute MXC CLI Tasks

All task recipes inside the `mxc` namespace are designed to be dynamic and accept custom target paths (representing environments or clusters) as well as trailing argument lists. They can be invoked in three main ways:

### 1. Zero-Configuration Defaults
If no arguments or environment overrides are supplied, tasks default to the target directory configured in the global `TARGET_DEFAULT` variable (defaulting to `cluster-home-mxc`):
```bash
# Validates parameters, schemas, and templates for the default target
just mxc::test

# Evaluates CUE definitions for the default target
just mxc::vet
```

### 2. Environment Variable Overrides
To target a different environment directory dynamically across any task without passing positional parameters, define the `MXC_TARGET` environment variable in your terminal session or prefix it to the command:
```bash
# Temporarily points to cluster-test-mxc and runs verification checks
MXC_TARGET=cluster-test-mxc just mxc::test
```

### 3. Inline Positional Overrides (Highest Precedence)
You can directly pass the target directory name as the first argument to any recipe. You can also append standard Kluctl or CUE flags at the end of the command:
```bash
# Tests a specific cluster folder and filters by specific tag lists
just mxc::test cluster-home-mxc --include-tag woodpecker

# Preview a live kluctl dry-run diff on a test environment
just mxc::diff cluster-test-mxc --include-tag harbor
```

---

## 🎨 Best Practices & Architecture Discoveries

During implementation, several gold-standard patterns were established to guide all future agent development:

### 1. Standardizing Subdirectories by Kubernetes Kind
To keep the environment-specific directories (such as `cluster-home-mxc/`) clean and highly readable, helper schemas and auxiliary configurations must not clutter the root.
* **Practice**: Group auxiliary configurations under a subdirectory named strictly after their primary Kubernetes resource `Kind` in plural (e.g. `cluster-home-mxc/networkpolicies/`).
* **Wiring**: Wire these modules up in the root environment package using clean, declarative imports and explicit assignments (e.g., inside `cluster-home-mxc/policies.cue` with `cluster: networkPolicies: networkpolicies.networkPolicies`).

### 2. Standardizing API Endpoints (The API vs Port Isolation Rule)
Never hardcode protocol-specific transport ports (such as SSH running on port 2222) inside standard REST API endpoints (like `RENOVATE_ENDPOINT`).
* **Rule**: Standard web/API integrations must target HTTP/HTTPS (ports 80/443) served by ingress reverse-proxies (like Nginx), letting the router translate raw SSH Git transport traffic independently.

### 3. Centralizing Generic Stack Defaults inside `mxc-library`
To respect the "dry-run, schema-validated parameters" model, common platform defaults (such as Velero S3 credentials patterns, S3 region and path-style configurations, or common port mappings) must be centralized as schema defaults inside `mxc-library/stacks/` rather than duplicated at the cluster-level. This guarantees that environment files (like `apps-infra.cue`) remain perfectly clean and elegant:
```cue
velero: stk_infra.#Velero // No verbose inline boilerplate blocks!
```

### 4. Optional Modular "Clean Stack" Layout & Pure CUE Overlays
To manage highly complex application stacks (e.g., Traefik, Authelia) that require auxiliary custom manifests (like Secrets, IngressRoutes, or custom CRs), we support transitioning from flat `.cue` stack files to organized subdirectories.

* **Optional / Escape-Hatch Only:** This is strictly optional. Do not use this directory nesting for simple or standard workloads (like game pods, single containers, etc.). Simple workloads must continue to use flat, single `.cue` files in `mxc-library/stacks/` to avoid unnecessary nesting and code boilerplate.
* **Zero-Jinja Overlays:** Inside modular subdirectories, auxiliary custom manifests are modeled as native CUE configurations under a `manifests/` or `overlays/` folder rather than legacy Jinja-templated YAML files. This ensures static edit-time validation and eliminates runtime string-replacement interpolation.

```text
mxc-library/stacks/infra/
+-- traefik/
    +-- traefik.cue                       # Core schema and parameter bindings
    +-- manifests/                        # Optional: Pure CUE schemas for auxiliary resources
        +-- cloudflare_api.cue            # Secret defined natively in CUE
        +-- ingress_dashboard.cue         # IngressRoute defined natively in CUE
```

### 5. CUE-Defined Kustomize Overlays (`kustomize.overlays`)
For application instances that require custom Kubernetes resources (such as `IngressRoute`, `Middleware`, or additional config maps) without creating complex subdirectory stacks or custom Helm values, developers can leverage the `kustomize.overlays` array.

* **Core Mechanism**: Developers specify raw Kubernetes API objects as native CUE values inside the `kustomize.overlays` list. The Kluctl adapter (`adapters/kluctl/projection.cue`) automatically maps these objects to `kustomize_overlays`.
* **Dynamic Serialization**: During compilation, these structured CUE objects are projected into a single `overlays/mxc-overlays.yaml` file, dynamically serialized into valid multi-document YAML via Jinja filters (`{{ obj | to_yaml }}`), and added to the Kustomize resource stream.
* **Benefits**:
  1. **Strong Typings**: Avoids typo errors in custom resource fields by validating them directly at compilation time.
  2. **Dry-Run Friendly**: Zero runtime text template interpolation or layout alignment issues.
  3. **Symmetry & Simplicity**: Retains the entire workload definition inside a single, clean `.cue` file.

Example:
```cue
hajimari: {
	appName: "hajimari"
	// ... standard fields ...
	kustomize: {
		namespace: "home"
		overlays: [
			{
				apiVersion: "traefik.io/v1alpha1"
				kind:       "Middleware"
				metadata: name: "hajimari-headers"
				spec: headers: {
					browserXssFilter:     true
					contentTypeNosniff: true
				}
			}
		]
	}
}
```

### 6. Reshaping and Automating the Projection Layer (Future Resiliency)
To stop the high frequency of manual updates within the `projection.cue` translation layers when new application features are added, we have established a strict plan to reshape and automate this pipeline.
* **Practice**: Avoid manually hardcoding specific parameters (like `reloader` or `restart`) inside the central `mxc/module/adapters/kluctl/projection.cue` kernel. Instead, future additions must favor highly generic metadata pass-through blocks, automated schema-driven code generation, and post-rendering validation checks (such as the KRM pipeline model).
* **Reference**: Refer to the central [**`TODO.md`**](TODO.md) file at the root of the `mxc/` context for detailed action items, design concepts, and development trackers.

### 7. Import-Alias Naming Convention for `mxc-library/stacks/*` Packages
Every `cluster-*-mxc/apps-*.cue` file imports one or more `mxc-library/stacks/<name>` packages and binds each to a short alias. The established convention is `s` + a 3-4 letter abbreviation of the stack folder name — e.g. `sinf` (`stacks/infra`), `snet` (`stacks/networking`), `scic` (`stacks/cicd`), `smed` (`stacks/media`), `sgam` (`stacks/game`), `shmr` (`stacks/home/homarr`), `stg` (`stacks/storage`). `mon` (`stacks/monitoring`) is the one deliberate exception, chosen as a readable shortcut.

* **Hard rule — never alias to the bare category name:** Do not set the alias equal to the `cluster.apps.<category>` field name it will be used under (e.g. importing `stacks/cicd` as `cicd` inside a file that defines `cluster: apps: cicd: { ... }`). CUE resolves a bare identifier from the *nearest enclosing scope* — when the alias matches the enclosing struct field's own label, the reference inside that field's value resolves to the field itself (self-reference), not the file-level import. The import is then never actually consumed, and `cue vet` fails with `imported and not used`, even though the alias visibly appears in the file.
* **Why the `s`-prefix convention already avoids this**: none of `sinf`/`snet`/`scic`/`smed`/`sgam`/`shmr`/`stg` collides with any `cluster.apps.<category>` key (`infra`, `networking`, `cicd`, `media`, `game`, `home`, `storage`), so the collision only surfaces if the prefix is dropped in favor of the bare stack name.

### 8. Derive, Don't Duplicate
When a single logical value (an FQDN, a URL built from it, a hostname list) is needed in more than one place inside or across a struct, define it once and reference it everywhere else — never repeat the literal. A repeated literal is a latent bug: the two copies drift apart the moment one is edited and the other is forgotten.

* **Same-level sibling reference** — when both fields live in the same struct literal, reference the sibling field directly by name; no alias needed. `mxc-library/stacks/cicd/harbor.cue`:
  ```cue
  context: {
  	expose: ingress: hosts: core: string
  	// Derived from expose.ingress.hosts.core so callers only ever set one value
  	externalURL: "https://\(expose.ingress.hosts.core)"
  }
  ```
* **Cross-level reference via the `S=` self-alias** — when the second usage is nested deeper than the field it needs (e.g. a hand-rolled `context.ingress` needing the top-level `expose.http.fqdn`), use the stack's own `S=schema.#AppCore & {...}` alias instead of hardcoding a second literal. `mxc-library/stacks/infra/authelia.cue`:
  ```cue
  #Authelia: S=schema.#AppCore & {
  	context: ingress: main: hosts: [{host: S.expose.http.fqdn}]
  }
  ```
* **Local `let` binding at the override site** — when several fields at a single `cluster-home-mxc` override call site all need the same computed value, bind it once with `let` and reference the binding. `cluster-home-mxc/apps-cicd.cue`'s `woodpecker` override:
  ```cue
  context: server: {
  	let _fqdn = "woodpecker.int.\(cluster.network.domain)"
  	env: WOODPECKER_HOST: "https://\(_fqdn)"
  	ingress: {
  		hosts: [{host: _fqdn}]
  		tls: [{hosts: [_fqdn]}]
  	}
  }
  ```

### 9. Cross-App Context References as Composition
Stack definitions inside the same `mxc-library/stacks/<category>` directory share one CUE package (e.g. `package monitoring`), and CUE resolves identifiers at the package level, not per-file — a definition in one file can reference another definition's fields directly by name, with no import needed. Use this to eliminate cross-app duplication (a hostname, a service name) instead of copying the value into every app that needs it.

* **Example (monitoring stack)**: `#Grafana`'s datasource wiring references `#Mimir.kustomize.namespace` and `#Loki.appName` directly instead of each app separately hardcoding the others' namespace/service name. If `#Mimir`'s namespace ever changes, every consumer picks it up automatically.
* **Scope**: only within the same package (same category directory). Across categories/packages, use the normal override-site wiring (`cluster-home-mxc/apps-*.cue`) instead — don't add cross-package imports between stack files just to avoid one literal.

### 10. The Phased Deprecation & Backward-Compatibility Pattern
When refactoring schema-level fields or parameters in the core compiler schema (`mxc/module/schema/`), always maintain 100% backward-compatibility. Since external stack configurations (`mxc-library`) and target environments expect stable variables, schema updates must be executed using a **three-step phased deprecation pattern** rather than breaking immediate cuts:

1. **Step 1: Double-Representation & Auto-Derivation**: Keep legacy properties on the core interfaces (e.g., `#BaseAppAdapter`), but automatically compute/derive their values under-the-hood from the new source of truth. Mark the legacy properties clearly with a `// TODO: Deprecate...` comment.
2. **Step 2: Downstream Migration**: Update downstream repositories (`mxc-library` stacks) and user cluster configs to start consuming the new parameters/structures.
3. **Step 3: Cleanup**: Once all consumers have migrated, safely delete the legacy properties and their auto-derivation blocks from the core compiler schemas.

This ensures zero compilation or parameter-rendering disruption across target platforms during major refactoring efforts.

---

## 🌐 FQDN & `expose` Convention

`#AppCore.expose.<port>` is the generic, cross-app-category surface for ingress exposure. Two rules keep it unambiguous:

1. **Set `fqdn` explicitly at the `cluster-home-mxc` override site, not in the `mxc-library` stack file.** The stack file defines the app's shape (`ports`, `expose.<port>.target`); the concrete hostname is cluster-specific and belongs where `cluster.network.domain` is in scope, e.g.:
   ```cue
   hass: sinf.#HomeAssistant & {
   	expose: http: fqdn: "hass.svc.\(cluster.network.domain)"
   }
   ```
   Internal-only services use the `.svc.`/`.int.` zone-domain segments so the `apps-network.cue` comprehension (below) auto-routes them through the internal Traefik instance instead of the public one.
2. **When an app hand-rolls its own `context.ingress` block** (because it needs annotations/paths the generic `#Projection` can't express — e.g. `authelia`), set `expose.http.target: "none"` in the stack file. This tells `#Projection` not to also emit a second, duplicate `ingress.http`. Don't hardcode the hostname a second time inside the hand-rolled block — reference the same `#AppCore.expose.http.fqdn` value via the stack's `S=schema.#AppCore & {...}` self-alias, so there is exactly one source of truth for the hostname (see "Derive, Don't Duplicate" below). `mxc-library/stacks/infra/authelia.cue`:
   ```cue
   #Authelia: S=schema.#AppCore & {
   	...
   	context: ingress: main: hosts: [{
   		host: S.expose.http.fqdn
   		...
   	}]
   	tls: [{hosts: [S.expose.http.fqdn]}]
   }
   ```

### Zone-Based `ingressClass` Auto-Assignment
`cluster-home-mxc/apps-network.cue` runs a comprehension over *every* category in `cluster.apps` and *every* port in each app's `expose` map — not just `http` — and inspects each port's `fqdn` for the `.svc.`/`.int.` substrings. When found, it sets that port's `ingressClass: "zone-service-traefik"` automatically:
```cue
cluster: apps: {
	for _category, _apps in cluster.apps {
		"\(_category)": {
			for _appName, _app in _apps
			for _portName, _portVal in _app.expose
			let fqdnVal = [if _portVal.fqdn != _|_ { _portVal.fqdn }, ""][0]
			if strings.Contains(fqdnVal, ".svc.") || strings.Contains(fqdnVal, ".int.") {
				"\(_appName)": expose: "\(_portName)": ingressClass: "zone-service-traefik"
			}
		}
	}
}
```
Do not hand-set `ingressClass` on an app whose fqdn already carries `.svc.`/`.int.` — let the comprehension do it, to avoid the literal drifting out of sync across app files. `#AppCore.expose` is a required field that defaults to `{}`, so apps with no exposed ports at all (native-chart infra pieces like `metallb`/`velero`) simply contribute zero iterations here — no pre-unification guard needed. The condition only cares about the resolved `fqdn` value, not which category or port name it lives under, so the same comprehension covers `expose.http`, `expose.metrics`, or any other port key uniformly.

---

## ✅ App-Spec Review Checklist

Run through this before finishing any edit that touches an `mxc-library/stacks/**/*.cue` file or a `cluster-home-mxc/apps-*.cue` override:

1. **`// Schema:` header comment** points at the correct `apps.cue` schema anchor (top of file).
2. **Upstream source comment**: if the app wraps a specific upstream Helm chart, note the chart name/repo/version near the top or on `helmChart`.
3. **`deployment` is set** (now required, no default — see §5 above) and matches how `context` is actually shaped for that app.
4. **`expose.<port>`** is defined with an explicit `fqdn` at the override site (see convention above), and `target: "none"` is set in the stack file if `context.ingress` is hand-rolled.
5. **Secrets placement follows the existing rule** (inline env override vs. `#AppCore.secrets` field) — see "🔐 Secrets Resolution Strategy" above.
6. **`flavor` resolves to a named preset key**, not a typo — stack `_flavor` maps no longer have a `[_]: {}` catch-all, so an unrecognized flavor string now fails `cue vet` instead of silently resolving to `{}`. If you add a new flavor tier, add the named key to the stack's `_flavor` map, don't rely on a wildcard.
7. **`cue vet ./... -c`** (from the target cluster directory) is clean — the `-c` flag surfaces incomplete/concrete-check errors that plain `cue vet ./...` hides.

---

## 📜 Changelog & Migration Playbook (Adapting to Schema Changes)

When upgrading older cluster configurations, library stacks, or adapter projections, follow this agent migration playbook:

### 1. Workload Declarations (`apps.cue`): `#AppCore` ➔ `#App`
* **Change**: `#AppCore` is superseded by `#App` (unification of pristine `#App` with container intent facets `mxc.#AppSpec`).
* **Migration**:
  ```cue
  // Before:
  my_app: schema.#AppCore & { ... }
  // After:
  my_app: schema.#App & { ... }
  ```

### 2. Cluster Descriptors (`globals.cue` / `vars-env.cue`): `#ClusterConfig` / `#Cluster & #WithPlatform` ➔ `#Cluster`
* **Change**: Cluster definitions use `#Cluster`; `network?` and `apps?` are optional fields of that one type. Default profiles (`#DefaultsMxc` or `#DefaultsMxcLab`) are placed directly under `cluster.defaults` (AD-030).
* **Migration**:
  ```cue
  // Before:
  C=cluster: schema.#Cluster & schema.#WithPlatform & {
      defaults: schema.#DefaultsMxcLab & { ... }
  }
  // After:
  C=cluster: mxc.#Cluster & {
      defaults: schema.#DefaultsMxcLab & { ... }
  }
  ```

### 3. Storage Adapters (`fixtures.cue`): `#Storage.appSpec` ➔ `schema.#App`
* **Change**: Pristine `#App` is agnostic and does not declare container storage. Adapters evaluating storage volumes must type their input as `schema.#App` (or `mxc.#AppSpec`).
* **Migration**:
  ```cue
  // In adapter fixtures.cue:
  #Storage: {
      appSpec: schema.#App
      ...
  }
  ```

### 4. Fleet Management: Standalone (`#Cluster`) vs. Hierarchical Topology (`#Topology`)
* **Change**: Multi-cluster, multi-region cloud (AWS/GCP), and edge sites use `schema.#Topology` and recursive `schema.#Location` blocks (see [`docs/topology.md`](docs/topology.md) and [`demo/topology-multicloud/`](demo/topology-multicloud/)).
* **Migration**: Standalone clusters remain direct `#Cluster` without dummy topology wrappers; fleet setups wrap locations under `topology: mxc.#Topology & { ... }`.

### 5. Automated Agent Migration Skill
For automated agent-driven upgrades across repositories, refer to the local migration skill at:
* [`.agents/skills/mxc-migration/SKILL.md`](.agents/skills/mxc-migration/SKILL.md)

### 6. Reference Implementations & Phased Deprecation
* **Full-Featured Best-Practice (`cluster-home-mxc/`)**: Serves as the primary reference implementation for real-world deployments with all platform features active (MicroK8s, Traefik, categorized apps, Reloader annotations, SOPS secrets). Look here first when diagnosing schema interactions or writing advanced integrations.
* **Self-Contained Standalone (`demo/cluster-standalone/`)**: Serves as the zero-external-dependency baseline for CI and offline compiler testing.
* **Cluster-Local Boilerplate (`demo/chart-boilerplate/`)**: Shows the two mechanisms a cluster directory uses to avoid repeating itself: a `#ChartBoilerplate` mixin in a cluster-local package, and an `endpoints` table read by several apps. The mixin stays open at every level; the closed contract stays `#App`. See AD-036.
* **Backward-Compatibility Aliases**: To support gradual migration across external stack libraries (`mxc-library`), backward-compatibility aliases (`#AppCore: #App`) are maintained in `module/schema/`. The `platform` → `defaults` key rename (AD-030) is a deliberate exception: it is one hard pass with no alias window. Always follow the 3-step phased deprecation pattern before removing any other schema symbol.

---

## 🧪 Justfile & Recipe Testing (Both Layers, Every Time)

Any change to a `.just` recipe is validated at BOTH layers before the turn ends. "Works in the shell" is NOT "works in just" — each layer has its own parser and its own failure classes (a bash-valid heredoc at column 0 terminates the recipe for just's parser and breaks the whole file with `unknown start of token`).

1. **justfile layer (mandatory):** run a real `just` binary — `just --list` (parses the whole import/mod chain) and then invoke the touched recipe. If no `just` exists in the environment, fetch the static musl release binary once (`github.com/casey/just/releases`, `just-<ver>-x86_64-unknown-linux-musl.tar.gz`); it runs anywhere, no install needed.
2. **Interpreter layer (mandatory):** syntax-check the recipe body in its shebang language. Extract the body the way just does it (strip the recipe's leading indent), then `bash -n` (or `fish -n` for fish recipes). Never eyeball syntax.
3. **Functional stubs, never live clusters:** invoke recipes with a temp `PATH` holding stub `flux`/`kubectl`/`stern` executables that print known tables (including an overlong line) and exit 0/1 on demand. Force narrow widths via `COLUMNS=60` and assert no report line exceeds it. Agent sessions never talk to a live cluster to test a recipe.
4. **Recipe body lines keep their indentation.** A column-0 line ends the recipe. Prefer plain `echo` lines over heredocs inside recipes; if a heredoc is truly needed, indent its content AND terminator by the recipe indent (just strips it; the interpreter then sees them at column 0).
5. **Prefer bash shebangs for non-trivial recipe logic.** Fish burned us repeatedly here: `test` silently discards empty-string arguments (`test "" -ge 80` can evaluate true), `set VAR $empty_list` ERASES the variable, and a token containing an empty-list variable vanishes entirely (a `cut -c1-$VAR` degenerated into a bare `cut`). Cross-platform notes: do not use `cut` for character clipping (BSD vs GNU differ) — use `awk substr`; propagate report exit codes through wrapper functions with `${PIPESTATUS[0]}`.

### Size and ownership rules (moved from the parent repo 2026-11-23)

1. **A recipe is a dispatcher, not a program.** 3–15 lines. Keep the
   logic in the recipe itself (fish, jq, cue); do not add helper files
   under `mxc/module/lib/` for the published module — they end up
   distributed.
2. **One source of truth per model query.** A CUE expression used by
   more than one recipe lives in one place (`APP_INDEX_EXPR` in
   `mxc/module/mxc.just`). Literal `#` never appears in a justfile
   string; use the `\u0023` escape inside the CUE text.
3. **Model identity is `category/appKey`.** The namespace is where the
   payload lands, not part of an address. Never build a selector out of
   it.
4. **Never claim unverified behaviour.** Run the exact command, in both
   the success and the failure path, before reporting a result. A
   selector or index change must also keep `just mxc::test::all` green;
   add a self-contained gate for any new query.
5. **Debugging time is part of the task.** When a change touches
   addressing, rendering or export, budget for a full pass over: bare
   key, `category/appKey`, category-only, wrong plane, unknown name.
   Three regressions in this area (guarded namespace index, rendered
   FLUX column, resolver/export format mismatch) each cost a
   user-visible broken command.

---

## 🛠️ Verification Checklist (Before Ending Your Turn)

1. **Verify Compilation:** Ensure `just mxc::validate` and `just mxc::export` run in milliseconds with zero warnings and exit with **code 0**.
2. **Review Output:** Run `just mxc::export` and visually inspect that all default container ports are resolved, FQDNs are properly computed, and storage classes are correctly assigned.
3. **Never Manual Edit vars.yml:** If you need to change a port, volume, or IP, update it in the **CUE input source files** (`cluster-home-mxc/vars-env.cue` or schemas), then run `just mxc::export` to regenerate the output. Do not edit `cluster-home-mxc/vars.yml` directly.
4. **Validate against `mxc/demo`:** Any implementation under `mxc/` MUST be validated against the self-contained examples in `mxc/demo/`. Every new feature/schema MUST add its structure there as well (fixture, app, or projection consumer) so it stays covered by the future test suite and CI. A feature that only exists in a real cluster directory is not testable in CI. No new feature ships without an example proving it. If you did not touch `mxc/module/`, this check is N/A.
5. **Test recipe edits at both layers:** Any `.just` change MUST pass the justfile layer (`just --list` + invoking the touched recipe with a real `just` binary), the interpreter layer (syntax check of the dedented body), and a functional stub run — see **🧪 Justfile & Recipe Testing** above. A recipe change that was only read or reasoned about is not done.
