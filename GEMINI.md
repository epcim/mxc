# Local Agent Skill (Gemini): MXC Platform Architecture & CUE-Native Workflows

* **Name:** `mxc-platform-gemini`
* **Role:** Developer & Architect
* **Description:** Instruction manual and best-practice workflows specifically optimized for Gemini AI agents tasked with maintaining, extending, or refactoring the Model-X Configuration (MXC) framework.

---

## 🚀 Welcome, Gemini Agent!

This repository uses **MXC (Model-X Configuration)** as a type-safe, lightweight, and offline parameters compiler sitting upstream of **Kluctl**. MXC is not a configuration management system and does not replace Crossplane or any CM/IaC tool: an application deployment is never just the application — it spans adjacent platform resources (cloud load balancers, databases, DNS) and app-native config files, all cross-referencing the same IPAM, subnets, and domains — and MXC's sole job is compiling that cross-referenced parameter graph into validated inputs for existing deployment engines.

**What MXC is — and is not (30 seconds):** MXC **is** a parameters compiler that releases **each application as an OCI package** — values are written in **each tool's own upstream schema** (e.g. a native `fluxcd:` block, a chart's own `values` schema), and MXC fills in the **boilerplate defaults** that the cluster/location level then extends; released packages are fetchable, extendable, and overridable by other users the same way. MXC **is not** a configuration management system, a Crossplane replacement, a new dialect, or an engine lock-in: ArgoCD↔Flux CD, Terraform↔any IaC — swapping engines never rewrites app definitions.

**The flow you operate:**
1. **Vendor upstream schemas** (CRDs, chart `values.schema.json`, JSON Schema) so values validate in CUE (`schema-fetch-*` tasks).
2. **Start from the basic `#App` schema** — or refine your own.
3. **Assign app schemas as named instances** into `#Location` / `#Cluster` layouts — multi-location, multi-cluster, values cascade down to each app.
4. **Generate the artifacts**: Terraform variables, Kluctl deployment files, AWS resources, Flux CD resources, ArgoCD resources.

As a Gemini agent, you possess an exceptional understanding of **CUE Lang**'s logical unification merges, constraints, and strict mathematical schemas. Use these strengths to enforce flawless type-safety across the repository.

---

## 📁 Layout Boundaries

All MXC configurations are self-contained inside the workspace directory:

```text
mxc (as repo)
+-- cue.mod/
│   +-- registry.cue           # OCI module registry mappings (CUE_REGISTRY)
+-- module/                    # Publishable github.com/epcim/mxc module
│   +-- cue.mod/               # CUE module metadata (github.com/epcim/mxc)
│   +-- schema/                # Central, tool-agnostic validation rules
│   │   +-- apps.cue           # Workload intent schema (#App, #App)
│   │   +-- cluster.cue        # Compute boundaries & facets (#Cluster, #Network, #KubeSpec)
│   │   +-- defaults.cue       # Platform primitive (#Defaults) & profiles re-export
│   │   +-- platforms/         # Pure platform execution schemas (k8s, compose, aws, k0rdent)
│   │   +-- mxc/               # MXC reference profile & container facets (#ImageSpec, #KubeSpec, #DefaultsMxc)
│   │   +-- adapter.cue        # Decoupled output adapter interface (#Adapter)
│   │
│   +-- adapters/              # Platform Output Adapters (AD-003)
│       +-- app_template/      # bjw-s app-template logical projection
│       +-- kluctl/            # Generic Kluctl render manifests & overlays
│       +-- kustomize/         # Direct Kustomize manifest injections
│
+-- examples/                  # Tested, runnable cluster configurations
│   +-- cluster-standalone/    # Zero-dependency, self-contained reference
│   +-- cluster-homelab/       # Microk8s/kwok reference
│
+-- mxc.just                   # Self-contained task-runner module
```

> [!IMPORTANT]
> **Strict Root CUE Hygiene**: NEVER place loose `.cue` files in the repository root (`mxc/`).
> Tool or registry configuration files must live under `cue.mod/` (e.g. `cue.mod/registry.cue`) or `.config/cue/`, or use a leading underscore `_` to be ignored by package discovery.

---

## ⚡ Key Commands

Never run raw shell hacks. Always use the nested, parameterizable `just` task namespace:

```bash
# 1. Validate schemas & test export (falls back to demo/cluster-standalone if TARGET is '.')
just mxc::validate [TARGET]

# 2. Compile and output flat parameters (vars.yml) to stdout for a specific cluster
just mxc::export cluster-home-mxc

# 3. Generate Editor Autocompletion Schemas
just mxc::schema-export
```

---

## 🎨 Design Principles for Gemini Authors

### 1. Separate Workload Intent from Cluster Reality
* **Workload Spec (`apps.cue` / `#App`):** Focuses strictly on abstract developer requests (`expose: http: target: "ingress"`, storage sizes). Never leak internal container ports, VIPs, or physical subnets/domain suffixes here.
* **Infrastructure Spec (`cluster.cue` / `#Network` & `#KubeSpec`):** Maps logical intents to physical cluster capabilities (injecting `storageClass: "longhorn"`, base domains `example.com`, MetalLB IP pools, and VIP allocations). `#Network` keeps physical IPAM configurations isolated at the cluster boundary.

### 2. Standardizing API Endpoints (The API vs Port Isolation Rule)
Never hardcode protocol-specific transport ports (such as SSH running on port 2222) inside standard REST API endpoints (like `RENOVATE_ENDPOINT`).
* **Rule**: Standard web/API integrations must target HTTP/HTTPS (ports 80/443) served by ingress reverse-proxies (like Nginx), letting the router translate raw SSH Git transport traffic independently.

### 3. The Optional Field Evaluation Trap (Structural Pre-Unification)
In CUE, evaluating conditional assertions on an **absent optional field** inside an open struct results in an **incomplete condition** (`_` bottom / incomplete error). Collapse the open-ended index signature into a concrete instance before doing selection:
```cue
// Force unify ports with an empty map default
let portsVal = (appSpec & { ports: {} }).ports
let portsList = [for k, v in portsVal { k }]
let hasPorts = len(portsList) > 0 // Safely evaluates to true/false without halting!
```

### 4. Close Inner Schemas, Keep Outer Extension Surfaces Open
Use `close({...})` on deep, typo-sensitive configuration blocks so invalid keys fail immediately during validation. Keep only the outermost integration points open with `...` where additive composition is explicitly intended, such as plugin-style extension surfaces.

### 5. CUE-Defined Kustomize Overlays (`kustomize.overlays`)
For application instances that require custom Kubernetes resources (such as `IngressRoute`, `Middleware`, or additional config maps) without creating complex subdirectory stacks, use the `kustomize.overlays` list parameter.

* **Type-Safe Serialization**: Specify raw Kubernetes API objects as native CUE values in the `kustomize.overlays` list. The compiler projects these directly into `overlays/mxc-overlays.yaml`, serialized as multi-document YAML via Jinja, and includes them automatically in the Kustomize resource list.
* **No Side-Effects**: This allows for complete, verified workloads to be defined inside a single, clean `.cue` file, keeping everything structurally validated and eliminating dynamic variable interpolation errors.

Example:
```cue
hajimari: {
	appName: "hajimari"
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

### 7. The Phased Deprecation & Backward-Compatibility Pattern
When refactoring schema-level fields or parameters in the core compiler schema (`mxc/module/schema/`), always maintain 100% backward-compatibility. Since external stack configurations (`mxc-library`) and target environments expect stable variables, schema updates must be executed using a **three-step phased deprecation pattern** rather than breaking immediate cuts:

1. **Step 1: Double-Representation & Auto-Derivation**: Keep legacy properties on the core interfaces (e.g., `#BaseAppAdapter`), but automatically compute/derive their values under-the-hood from the new source of truth. Mark the legacy properties clearly with a `// TODO: Deprecate...` comment.
2. **Step 2: Downstream Migration**: Update downstream repositories (`mxc-library` stacks) and user cluster configs to start consuming the new parameters/structures.
3. **Step 3: Cleanup**: Once all consumers have migrated, safely delete the legacy properties and their auto-derivation blocks from the core compiler schemas.

This ensures zero compilation or parameter-rendering disruption across target platforms during major refactoring efforts.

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
* **Change**: Cluster definitions use `#Cluster`; `network?` and `apps?` are optional fields of that one type. Platform profiles (`#DefaultsMxc` or `#DefaultsMxcLab`) are placed directly under `cluster.defaults`.
* **Migration**:
  ```cue
  // Before:
  C=cluster: schema.#Cluster & schema.#WithPlatform & {
      platform: schema.#DefaultsMxcLab & { ... }
  }
  // After:
  C=cluster: mxc.#Cluster & {
      platform: schema.#DefaultsMxcLab & { ... }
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
* **Change**: Multi-cluster, multi-region cloud (AWS/GCP), and edge sites use `schema.#Topology` and recursive `schema.#Location` blocks (see `docs/topology.md` and `demo/topology-multicloud/`).
* **Migration**: Standalone clusters remain direct `#Cluster` without dummy topology wrappers; fleet setups wrap locations under `topology: schema.#Topology & { ... }`.

### 5. Automated Agent Migration Skill
For automated agent-driven upgrades across repositories, refer to the local migration skill at:
* [`.agents/skills/mxc-migration/SKILL.md`](.agents/skills/mxc-migration/SKILL.md)

---

## 🛠️ Verification Checklist (Before Ending Your Turn)

1. **Verify Compilation:** Ensure `just mxc::validate` and `just mxc::export` run in milliseconds with zero warnings and exit with **code 0**.
2. **Review Output:** Run `just mxc::export` and visually inspect that all default container ports are resolved, FQDNs are properly computed, and storage classes are correctly assigned.
3. **Never Manual Edit vars.yml:** If you need to change a port, volume, or IP, update it in the **CUE input source files** (`cluster-home/vars-env.cue` or schemas), then run `just mxc::export` to regenerate the output. Do not edit `cluster-home/vars.yml` directly.
