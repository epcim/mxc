# Model X Configuration (MXC)

**MXC** is an open-ended project, built while it is being used: a declarative, type-safe **parameters compiler** in CUE lang. Its unit is the **application package** — an application, or a set of microservices forming one, with its instances — bundling every definition needed to deploy, instantiate, and configure it. Only the wrapper is MXC-custom; the resources inside are upstream schemas and formats, or pieces of them. The CI/CD is generated from the package, and MXC tooling helps you orchestrate, publish, and use these packages within your CI/CD systems. It is **not** a configuration management system, and it replaces nothing — not Crossplane, not Helm, not Kustomize.
You can be 100% sure there is a human behind core concepts design and code reviews.

_(By following further, please acknowledge you have been warned that most of the rest of the README and the DOCS are written by agents)._

---

## ⚡ What MXC Is — and Is Not

*(Thirty seconds of reading. Then try it before you judge it.)*

**At its core:**

- **Not a configuration management system.** It replaces nothing — not Crossplane, not
  your CM/IaC portfolio. It sits upstream of the deployment engines and feeds them
  compiled parameters.
- **A practical example of CUE used as a configuration layer**, for anything.
- **A `cue export` of unified variable trees** into the output a consumer requires.
- **A primitive schema for deployment configuration**, from one standalone application to
  cluster- and topology-aware infrastructure.

| MXC **is** ✅ | MXC **is not** ❌ |
|---|---|
| A compiler that releases **each application as an OCI package**. Once released, other users fetch it, use it, extend it, and override it — the same way you built it. | A configuration management system — nor a Crossplane / resource-definition replacement. |
| **Generic**: values are written in **each tool's own upstream schema**. An app can carry a `fluxcd:` block that fully follows the Flux CD upstream schema; a chart's values follow that chart's official schema. | Just a bundle of Helm values or Kubernetes manifests — and never a new dialect of anything. |
| **Boilerplate-free**: you never hand-write every line of a HelmRelease. MXC brings the defaults into the app, and the cluster/location level extends them (storage class, ingress, network…). | An engine lock-in: ArgoCD today, Flux CD tomorrow; Terraform for AWS today, something else the day after — swapping engines never rewrites your app definitions. |

**The flow, in four lines** — a practical example you can use directly in your own development:

1. **Vendor upstream schemas**: MXC's tooling fetches them (CRDs, chart `values.schema.json`, JSON Schema) so your values validate against them in CUE.
2. **Start from the basic `#App` schema** — or refine your own.
3. **Assign application schemas as named instances** into `#Location` / `#Cluster` layouts: multi-location, multi-cluster architectures, with values cascading down to each app's needs.
4. **Generate the actual artifacts**: Terraform variables, Kluctl deployment files, AWS resources, Flux CD resources, ArgoCD resources — and more.

**What MXC is:** an open-ended project, built while it is being used. The unit is the **application package**: an application — or a set of microservices forming one — together with its instances, bundling every definition needed to deploy, instantiate, and configure it. Only the wrapper is MXC-custom; the resources inside are upstream schemas and formats, or pieces of them. The CI/CD is generated from the package, and MXC tooling then helps you orchestrate, publish, and use these packages within your CI/CD systems.

---

## 🧭 Ideas

> ### Bring your own schema — speak upstream's grammar.

### What the idea means, in plain words

| Part of the idea | Meaning here |
|---|---|
| **Your infra** | Homelab, edge, or a 1000-node fleet. `#App`, `#Cluster`, `#Topology` describe **your** machines. Not ours. |
| **Your own schema** | Your app contracts, your stacks, your provider bindings (`infisical.#Infisical`, `vault.#Vault`, your own `acme.xc.*` packages) plug into the tree. The engine dispatches on **your** schema value — never on field names. |
| **Upstream's grammar** | Kustomize, Helm, ArgoCD, Docker Compose, CRDs: the vocabulary and the truth come from **upstream**, not from us. No DSL wrappers, no invented dialects (see [100% Upstream Schema Foundation](#-key-architectural-patterns--the-configuration-kernel)). When upstream changes the language, you change with it — at compile time, not at 3 AM in production. |

### Why not OAM, or a Backstage catalog, to describe apps and infrastructure?

Because those models describe an **application**, and the thing that breaks at 3 AM is
the **technology underneath it**. OAM and a Backstage catalog are intent-and-catalogue
layers: a component, its traits, its owner, its links. None of them knows what a
Cilium `CiliumEgressGatewayPolicy`, a Helm value path, or a CRD field must be. MXC is the
layer that does, and it emits exactly what the engine consumes.

| Question | OAM / Backstage | MXC |
|---|---|---|
| What it models | app intent, traits, catalogue metadata | parameters the engine consumes |
| Where truth lives | a generic platform model | the upstream schema of the actual tool |
| What you write | a spec in their vocabulary | your CUE, dispatching on your values |
| Failure mode | the model cannot say what the engine needs | a field upstream does not have |

**MXC is not a rival model, and you are not locked in.** Every MXC output is plain
YAML/JSON/CUE from `cue export`, so the direction you need is available:

- **export to them**: the compiled cluster and app tree is a normal document. A
  projection into an OAM-shaped or Backstage-shaped payload is a small adapter, not a
  rewrite — the same way the Flux, Kustomize and Kluctl adapters work today;
- **import from them**: a catalogue or IPAM system behind a documented API (NetBox,
  Backstage) can be read as data and unified into the tree, because the schemas carry
  field-level meaning.

What this project declines to do is **invent a second generic application model** on top
of the engines and then translate back down. That second model is where lock-in starts:
it becomes the only place the truth is written, and the day it cannot express a field,
the workload is blocked. Keeping the model at the technology layer means the escape route
is always open — stop using MXC and the output is still the YAML the engine already
accepts.

### Using it: three lines

1. **Describe** — write your values as CUE against the package schemas: a cluster file
   (`mxc-clusters/<cluster>/`), an app instance, a stack. No new dialect: fields are the
   upstream chart's or CRD's, already typed.
2. **Validate** — `just mxc::cue::vet` (= `cue vet ./...`). Every value is unified with its
   schema; a misspelled key, a wrong type or a missing required field fails *here*, with
   the file and line, not on the cluster.
3. **Emit** — `just mxc::render -d mxc-clusters/<cluster>` (a thin wrapper over
   `cue export`) produces the payload the engine reads; `just mxc::flux::diff` shows what
   that payload would change before anything is applied.

### Testing and publishing: what the recipes actually run

`just mxc::test::all` is the CI gate, and it is not a wrapper around one command. It runs
three groups and **aborts at the first failure** (`; and` chaining, not one command per
line):

| Group | What it proves | Raw equivalent |
|---|---|---|
| Core schemas | every `.cue` under `module/schema/` compiles | `cue vet ./schema/...` |
| Fixtures and contracts | defaults fold, chart boilerplate, package split, index, app contract, alpha | `cue vet -c ./test/flux_chart.cue` + the `test::` recipes |
| Examples | `mxc/examples` still compiles, so a feature is never only in one real cluster | `cue vet ./examples/...` |

Each helper is a short recipe over a `cue` call: the recipe adds cluster resolution,
registry config and ordering, and the raw command above still works on its own.

Publishing keeps the same order — checks first, push last:

```fish
just mxc::packages::publish mxc 0.4.2   # tidy --check, vet, publish --dry-run, push
cue mod publish 0.4.2                   # the raw call the recipe wraps
```

Your schema becomes a module other people can import; that is how the grammar flows on and
how *you* become upstream for the next person.

*(A human approved this section. The agents only did the typesetting.)*

---

## 👥 Who uses it, and for what

MXC is a declarative, type-safe, compile-time-validated **deployment parameters
compiler**: it separates developer intent from the runtime engines, then compiles the
inputs — the engines you already use do the deploying.

🚀 **Documentation**: [GitHub Pages Site](https://epcim.github.io/mxc) — live compilation
examples and the technical specs.

Authors use MXC for:
- defining and operating multiple private/business K8s lab clusters (as show-cased in this repository)
- publishing their own `#App` packages as CUE OCI artifacts under their own namespace
  (`mxc.apealive.traefik`, …), so another operator imports that package and overrides it
  with their setup — see [Publishing and consuming packages](#-who-publishes-what)
- enterprise setups, with extended [`#Topology`, `#Location`, `#Cluster`](#-core-schema-mapping--hierarchy-90-of-configurations) schemas (adapted to private platforms) and custom [`#Adapter(s)`](#-multi-engine-adapters--lifecycle-pipeline), to deploy and configure complex multi-cluster and multi-location application stacks

---

## Table of Contents

- [Problem Statement & Modern Context](#-problem-statement--modern-context)
  - [The 2026 CI/CD Reality & SRE Challenges](#-the-2026-cicd-reality--sre-challenges)
  - [MXC's Scope & Ambitions](#-mxcs-scope--ambitions)
- [Key Architectural Patterns & The Configuration Kernel](#-key-architectural-patterns--the-configuration-kernel)
  - [Project Vision & Design Intent](#-project-vision--design-intent)
  - [Core Philosophy](#-core-philosophy)
- [Who publishes what: packages, not a central catalog](#who-publishes-what-packages-not-a-central-catalog)
- [Core Schema Mapping & Hierarchy](#-core-schema-mapping--hierarchy-90-of-configurations)
- [Multi-Engine Adapters & Lifecycle Pipeline](#-multi-engine-adapters--lifecycle-pipeline)
- [Core Features & Advanced Capabilities](#-core-features--advanced-capabilities)
  - [OCI Packaging Specification & The Universal Artifact Plane](#-oci-packaging-specification--the-universal-artifact-plane)
  - [Dependency Management & Upstream Includes](#-dependency-management--upstream-includes)
  - [The Hybrid Schema Model](#-the-hybrid-schema-model)
  - [Upstream Chart & CRD Schema Vendoring](#-upstream-chart--crd-schema-vendoring)
  - [Pure CUE-Defined Kustomize Overlays](#-pure-cue-defined-kustomize-overlays)
  - [Scoped Sizing Flavors & Self-Unifying Merges](#-scoped-sizing-flavors--self-unifying-merges)
  - [Network Topology & IPAM Schema (#Network)](#-network-topology--ipam-schema-network)
  - [Multi-Cluster & Multi-Cloud Fleet Topology](#-multi-cluster--multi-cloud-fleet-topology-topology--location)
  - [Multi-Adapter Pipelines & Polymorphic Context](#-multi-adapter-pipelines--polymorphic-context)
- [Quick Start Guide for #Cluster usage for K8s deployments](#-quick-start-guide-for-cluster-usage-for-k8s-deployments)
  - [Architecture & Core Components](#-architecture--core-components)
  - [Target Deployment Engines](#-target-deployment-engines)
  - [Usage Instructions & 4-Stage Lifecycle](#-usage-instructions--4-stage-lifecycle)
- [Example Setup Walkthrough](#-example-setup-walkthrough)
- [Schema Migrations](#-schema-migrations)
- [Future-Proof OCI Portability](#-future-proof-oci-portability)
- [Related Projects — Complements, Not Competitors](#-related-projects--complements-not-competitors)
- [Possible Integrations (with short examples)](#-possible-integrations-with-short-examples)
- [AI Agents & LLM Processing Guide](#-ai-agents--llm-processing-guide)

---

## 🚨 Problem Statement & Modern Context

**An application deployment is never just the application.** Deploying a workload to Kubernetes (or any other platform) usually means deploying other resources with it — say a Kubernetes application that also needs an AWS load balancer in front and an AWS RDS Postgres database behind it — plus delivering the application's own configuration files, which you rarely want to inline into Helm values because they become hard to operate there later. And none of these artifacts are independent: cloud configurations, values and variables, application resources, Helm values, and app config files cross-reference each other — they all hang off the same IPAM (which subnets are usable), the domain names in use, and each other's endpoints.

Traditional configuration management systems attack this by managing multiple configuration levels together, coming up with their own configuration model, or shipping a gitops-specific way to deploy. MXC refuses all three roles: it is not a configuration management system at all. It compiles this cross-referenced parameter graph once — at compile time, with every reference resolved and validated — and projects the results to the deployment engines you already use.

While you can have 200+ Helm charts, one day you have to configure their `values` (applicable across physical, cloud, and container infrastructures). Your input values are not just application deployment parameters like "Helm Values" — in reality, they come from multiple domains:
* **Network Infrastructure Data**: Subnets, VLANs, NetBox IPAM registers, VIP pools (governed by [`#Network`](#-network-topology--ipam-schema-network)).
* **Secrets Management**: Decrypted tokens, certificates, credentials.
* **Destination Cloud Metadata**: AWS, GCP, Azure, Proxmox provider variables.
* **Service-Specific Configurations**: Service endpoints, cross-references, and shared global parameters.
* **Multi-Environment Matrices**: Dev, Test, Prod with microservices deployed across different stacks and version matrices.
* **Multi-Format Artifacts**: Not just container images, but K8s/Docker Compose templates, config files, CI/CD pipelines, Terraform states, and real data assets.

### ⌛ The 2026 CI/CD Reality & SRE Challenges
In 2026, CI/CD tools evolved into a colorful myriad of enterprise options. A major shift occurred away from traditional configuration management for physical and virtual machines toward declarative, distributed, cloud-, and Kubernetes-based infrastructures. Beside all positives that Kubernetes brings, the fundamental problem of configuration explosion was not fully solved.

Tools and priorities focused heavily on agile development and developer-friendly workflows. SREs, DevOps engineers, and architects designing, deploying, and operating 1000+ node production clusters with hundreds of microservices and data pipelines face real configuration management challenges at scale.

### 🎯 MXC's Scope & Ambitions
MXC is **not a configuration management system at all** — and it is not a Crossplane replacement (nor a replacement for any CM/IaC engine in your portfolio). It is much smaller with focused ambitions: a **type-safe, declarative parameters compiler** that unifies one deployment graph — the application, its adjacent platform resources (load balancers, databases, DNS), and its app-native configuration files, with IPAM/subnet/domain cross-references resolved — and generates clean, validated inputs for your traditional CI/CD systems and deployment engines at the end of the chain.

It is solid for small-footprint deployments, homelabs, and edge; a PoC and inspiration for large-scale platforms, while honestly highlighting the pros and cons of CUElang as a configuration language. See [Target Deployment Engines](#-target-deployment-engines) and [4-Stage Lifecycle](#-usage-instructions--4-stage-lifecycle) for operational workflows.

**Maturity & funding — the honest banner.** MXC is immature and has no funding; understand it as an **example**. You may use it or not — you do not need it as a project, you need it as a **tool**: if you like it, form your deployments on your own. The tool fetches upstream schemas, binds them with your configuration, and leverages CUE to validate — a values/configuration delivery system, and no more. It exists because earlier standards were not flexible enough to define complex application deployments in microservice architectures.

---

## 🧬 Key Architectural Patterns & The Configuration Kernel

MXC is built around four core architectural patterns that combine developer intent with platform tool realities:

```text
┌─────────────────────────────────────────────────────────────────────────────────────────┐
│ #Topology (Global Graph)                                                                │
│                                                                                         │
│   ┌─────────────────────────────────────────────────────────────────────────────────┐   │
│   │ #Location (Provider / Region / DC / Zone / Rack / Site / ID | locationRefs)     │   │
│   │                                                                                 │   │
│   │   #Defaults Defaults (#Defaults.k8s, #Defaults.argocd, #Defaults.compose)        │   │
│   │   e.g., storageClass: "longhorn", argocd: { project: "infra" }                  │   │
│   │                                                                                 │   │
│   │   ┌─────────────────────────────────────────────────────────────────────────┐   │   │
│   │   │ #Cluster / #Node (Compute Platform Target)                              │   │   │
│   │   │   Inherits Location Platform Defaults                                   │   │   │
│   │   │                                                                         │   │   │
│   │   │   ┌─────────────────────────────────────────────────────────────────┐   │   │   │
│   │   │   │ #App (Workload Intent)                                          │   │   │   │
│   │   │   │   Inherits Platform Defaults + Custom App Overrides             │   │   │   │
│   │   │   └────────────────────────────┬────────────────────────────────────┘   │   │   │
│   │   └────────────────────────────────┼────────────────────────────────────────┘   │   │
│   └────────────────────────────────────┼────────────────────────────────────────────┘   │
└────────────────────────────────────────┼────────────────────────────────────────────────┘
                                         ▼
                   UNIFIED CUE CONFIGURATION KERNEL
                                         │
                        Evaluated by Adapters (AD-003)
                                         │
             ┌───────────────────────────┴───────────────────────────┐
             ▼                                                       ▼
  Application Runtime Artifacts                           Deployment CI/CD Pipeline Artifacts
  • Rendered K8s Manifests / Helm Values                  • Kluctl Targets & Deployment Manifests
  • docker-compose.yml / Kustomize Overlays               • ArgoCD Application / ApplicationSet CRs
  • Container ConfigMaps & Secrets                        • Woodpecker / GitHub Actions Pipelines
```

### 1. Topology & $N$-to-$N$ Locations Graph Pattern (`locationRefs`)
Rather than modeling infrastructure as a rigid hierarchy, MXC models global deployments as a graph of `#Location` nodes connected via **$N$-to-$N$ references (`locationRefs`)** (see [Core Schema Mapping](#-core-schema-mapping--hierarchy-90-of-configurations)):
- A `#Location` represents a physical site, cloud region (AWS `us-east-1`, GCP `europe-west1`), edge host, or network routing domain.
- Using `locationRefs`, locations link subnets, Transit Gateways, NetBird VPN meshes, and DNS resolvers dynamically across cloud boundaries without hardcoded IP addresses or duplicated routing tables.

### 2. Hierarchical Parameter Cascades & Independent Package Composition
Parameters defined higher in the topology hierarchy (`#Topology` ➔ `#Location` ➔ `#Cluster`) **automatically propagate down and cascade to child nodes and `#App` instances**:
- **Global & Cloud Provider Defaults**: Define platform-wide, cloud, and network metadata once at the `#Location` or `#Cluster` level:
  - **Cloud & Network Infrastructure**: AWS Account ID, Region Name, Availability Zones (AZs), VPC IDs, and Load Balancer (LB) subnet pools automatically propagate down to IaC modules, ingress controllers, and services.
  - **`#Defaults.k8s`**: Global `storageClass: "longhorn"`, `ingressClass: "traefik"`, `baseDomain: "example.com"`.
  - **`#Defaults.argocd`**: Global `project: "infrastructure"`, `destination.server: "https://kubernetes.default.svc"`, `syncPolicy.automated: { prune: true }`.
- **Automatic `#App` Inheritance**: All `#App` instances defined under a location or cluster automatically inherit these platform and network parameters, requiring developers to specify only workload-specific overrides (image tag, ports, replicas).
- **Independent Package & Location Composition**: Users are not restricted to inline definitions. Complete location architectures, cloud provider schemas, or application stack portfolios can be imported directly from **independent external CUE packages or OCI modules** (`import "github.com/company/mxc-aws-us-east-1"` or `import "github.com/epcim/mxc-library/stacks/infra"`). Through CUE's unification (`&`), imported packages seamlessly merge with local environment configurations.

### 3. 100% Upstream Schema Foundation
A foundational design choice of MXC is that **all platform schemas are 100% based on official upstream specifications**:
- `#Defaults.k8s` and Kustomize patches embed upstream Kustomize specs (`external.#Kustomization`).
- `#Defaults.argocd` directly embeds official ArgoCD `Application` & `ApplicationSet` CRD schemas.
- `#Defaults.compose` uses official `cue.dev/x/dockercompose.#Schema`.
- Helm chart values validate against official `values.schema.json` files (see [Upstream Schema Vendoring](#-upstream-chart--crd-schema-vendoring)).

MXC does **not** create artificial DSL wrappers over platform tools. You write native tool properties, protected by compile-time CUE type checking.

### 4. Final Configuration Kernel & Dual Derived Artifacts
By unifying upstream platform schemas with abstract `#App` workload intent, MXC produces a single, compile-time verified **Final Configuration Kernel** (the evaluated CUE value tree). 

From this unified configuration kernel, MXC [**Adapters**](#-multi-engine-adapters--lifecycle-pipeline) derive two complementary sets of artifacts:
1. **Application Runtime Artifacts**: Rendered Kubernetes YAML manifests, Helm `values.yaml`, `docker-compose.yml` files, Kustomization overlays, and container config maps.
2. **Deployment CI/CD Pipeline Artifacts**: Kluctl deployment target descriptors, ArgoCD `Application` / `ApplicationSet` custom resources, Woodpecker / GitHub Actions workflow manifests, and Terraform / OpenTofu variable files.

### 5. Upstream Foundation & Right-Extending Domain Package Drill-Down
In real-world operations, users are expected to structure their CUE configurations across **distinct organizational package boundaries**:
- **Upstream Foundation Kernel (`github.com/epcim/mxc`)**: `mxc` serves as the upstream core configuration primitive. It provides the central schema types (`#App`, `#Cluster`, `#Defaults`, `#Topology`), base rendering adapters (Kluctl, Kustomize, Docker Compose, ArgoCD), and compilation rules.
- **Unified Root Domain & Right-Extending Namespaces (e.g. `acme.xc`)**: CUE package namespaces do not use Java-style reverse domains (`com.acme...`); instead, all packages live under a single unified organizational domain (e.g., `acme.xc`) and **extend to the right**:
  - **Infrastructure & Domain Packages**: `acme.xc.infra.network`, `acme.xc.proj.aws`, `acme.xc.cluster.home-mxc`.
  - **Subject & Sub-Application Packages**: `acme.xc.apps.payments`, `acme.xc.apps.analytics`, `acme.xc.proj.<stack>`.
- **Subject & Sub-Application Package Drill-Down**: Workloads are organized into dedicated subject and sub-application packages (`acme.xc.apps.<app>`). Each subject package drills down into specific domain schemas and inherits global location/cluster defaults.
- **Modular Composition via CUE Imports**: By importing upstream `mxc` primitives and custom organizational packages (`import "github.com/acme/infra/network"` or package unification `package acme.xc.apps.payments`), CUE's unification (`&`) automatically merges top-level platform defaults, network IPAM registers, and sub-application overrides into a single, type-safe compilation target without code duplication.

---

### 🎯 Project Vision & Design Intent

MXC is an open **design intent and unified integration framework** to wrap around existing and future tooling while remaining consistent and type-safe:

* **Upstream Tool Schemas**: Directly implements native schemas (Kubernetes, Helm, Kustomize, Docker Compose, ArgoCD, Terraform; see [The Hybrid Schema Model](#-the-hybrid-schema-model)).
* **Multi-Domain Operational Synergy**: Processes data across network IPAM, secrets, cloud metadata, and app specs to drive diverse operational procedures — from building software & service catalogs, to preparing Terragrunt `.hcl` data for IaC provisioning, to rendering K8s/Compose manifests.
* **End-to-End Data Vision (NetBox, Backstage, diagrams)**: when a system lives behind a known API and schema — NetBox for IPAM, Backstage for the service catalog — MXC can process its data, *but only because every field is end-to-end documented*. That unlocks derived artifacts: **IP/port connection matrices** built from NetBox + application data, stored into Backstage or rendered into diagrams — or read back from Backstage with the right tooling.
* **Precision Projection & Anti-Overload**: Strips unneeded configuration noise and projects only the precise parameters required for a given target, preventing backend controllers, MCP servers, and AI LLMs from being overloaded by excessive context.
* **External Catalogs & AI/MCP**: Integrates with **NetBox IPAM**, Microservice catalogs, and **Model Context Protocol (MCP)** servers (see [AI Agents Guide](#-ai-agents--llm-processing-guide)).
* **Proven Architectural Lineage**: Follows the offline parameter compiler pattern of **SaltStack + `reclass`**, **Puppet + `Hiera`**, and **Jsonnet + `qbec`/`tanka`** powered by CUE's compile-time type-safety.

---

### 💡 Core Philosophy

1. **Zero Steep Learning Curve**: Pure declarative CUE data (JSON/YAML superset). No imperative macros or hidden DSLs.
2. **Direct Upstream Fidelity**: Embeds native specifications directly (Kustomize, Docker Compose `cue.dev/x/`, Helm, CRDs; see [Hybrid Schema Model](#-the-hybrid-schema-model)).
3. **Multi-Platform Agnosticism**: the target runtime is a schema value, not an
   assumption. Pluggable runtime domains live in
   [`schema/mxc/runtimes/`](module/schema/mxc/runtimes/): `runtimes.#K8s` (distributions,
   storage-class mapping, ingress, scoped Helm/Kustomize engines), `runtimes.#Compose`,
   `runtimes.#Aws`, `runtimes.#K0rdent`. Bare metal, Proxmox and NetBox are *inputs* to
   the tree (addressing, placement, IPAM), not a runtime — they are where the machines
   come from, and the workload schema does not care which (see
   [Target Deployment Engines](#-target-deployment-engines)).
4. **Trusted Data Foundation for AI & Automation**: Just as modern data processing relies on clean, structured data foundations to prevent "garbage-in, garbage-out" (GIGO), MXC provides a type-safe CUE kernel where strict compile-time validation (`cue vet`) ensures AI agents and CI/CD pipelines operate on verified, hallucination-free configuration data (see [AI Agents Guide](#-ai-agents--llm-processing-guide)).
5. **Context Trimming & Precision Delivery**: Strips configuration noise to deliver only the minimal parameters needed for specific target engines, Terragrunt `.hcl` modules, software catalogs, or MCP/AI agent context windows.
6. **Pristine Primitives & Profiles**: Neutral primitives ([`#App`, `#Cluster`, `#Defaults`, `#Topology`](#-core-schema-mapping--hierarchy-90-of-configurations)) paired with an optional reference profile (`schema/mxc/`).
7. **OCI-Native Universal Artifact Standard**: Positions configurations as first-class OCI artifacts (`github.com/epcim/mxc`), unifying CUE configuration modules in central enterprise registries alongside container images, AI/LLM models, Helm charts, and schemas (see [OCI Packaging Specification](#-oci-packaging-specification--the-universal-artifact-plane)).

---

## 📦 Who publishes what: packages, not a central catalog

There is no central chart repository here, and that is deliberate. **Every operator
publishes their own packages**, from their own namespace, and everyone else consumes them
as a base.

| Central Helm model | MXC model |
|---|---|
| one upstream repo owns each chart | each operator owns their packages, e.g. `mxc.apealive.traefik` |
| a chart is generic, values are bolted on | a package is *already opinionated*: schema, defaults, adapters, and the operator's real values |
| you fork a chart to change it | you `import` the package and unify (`&`) your deltas over it |
| the registry is the product | the package is the product; the registry is just transport |

A published package is expected to be **complete**: the CUE `#App` schema, the adapter
projections, the vendored upstream schema bits, and the values the author actually runs. It
is not a skeleton with placeholders — that is what upstream charts already are.

```cue
// Consume someone else's package, override it for your environment.
import traefik "github.com/epcim/mxc-library/stacks/infra/traefik"

cluster: apps: edge: traefik: traefik.#Traefik & {
    values: service: type: "LoadBalancer"
    kustomize: namespace: "edge"
}
```

The [`mxc-library` repository](https://github.com/epcim/mxc-library) still exists and still
holds a portfolio of stacks — as **one publisher's packages**, useful as a reference and as
a starting point. It is not a gate: your `mxc.app/` directory is a valid package source, and
so is a private registry, a corporate Git host, or an OCI tag per release.

### 2. Multi-Library Composition (Mixing Public & Corporate Portfolios)
MXC is designed for open composition. End-users are not restricted to a single monolithic library. Instead, they can mix and match multiple independent CUE stack libraries by declaring imports inside their cluster or host configuration.

Because CUE values are merged via **unification (`&`)**, multiple imported libraries define different aspects of the environment, and the CUE compiler merges them into a single coherent deployment profile:

```cue
// Illustrative: `mxc-library` is public, the second path stands for your own
// private registry, so this block does not compile as written.
package mxc

import (
    "github.com/epcim/mxc-library/stacks/infra"
    "github.com/acme/mxc-platform-library/stacks/databases"
)

cluster: apps: {
    // Category keys are not the import names: a field label shadows an import
    // of the same name, so `infra: { ... infra.#Traefik ... }` would not resolve.
    platform: {
        traefik: infra.#Traefik
        grafana: infra.#Grafana
    }
    data: {
        postgres: databases.#EnterprisePostgres & {
            flavor: "large"
        }
    }
}
```

### 3. Conditional Infrastructure Domains (Selective Validation Pattern)
In complex deployments, libraries often define configurations for platform resources like AWS VPCs, EKS clusters, Proxmox hypervisors, or Unifi switches. 

MXC uses the **Selective Validation Pattern** so schema validation constraints for inactive domains are **only activated** if the domain is explicitly enabled:

```cue
// Conditional Block: validated ONLY if enabled is explicitly set to true
#AwsConfig: {
    enabled: bool | *false
    if enabled == true {
        region:      string & =~"^[a-z]{2}-[a-z]+-[0-9]$" // e.g. "us-east-1"
        accessKeyId: string & != ""
        vpcId:       string & =~"^vpc-[0-9a-f]+$"
    }
}
```

---

## 🗺️ Core Schema Mapping & Hierarchy (90% of Configurations)

MXC maps 90%+ of infrastructure, cloud, edge, and workload configurations using just **4 pristine primitives**:

```text
┌────────────────────────────────────────────────────────────────────────┐
│ #Topology (Root Graph / Document)                                      │
│                                                                        │
│   ┌────────────────────────────────────────────────────────────────┐   │
│   │ #Location (Provider / Region / DC / Zone / Rack / Site)        │   │
│   │                                                                │   │
│   │   locationRefs: ["cloud.aws.us-east-1", "cloud.aws.us-west-2"] │   │
│   │   platform:     { engine: "k8s", clusterType: "eks" }          │   │
│   │   // OR:        { compose: { networkMode: "host" } }           │   │
│   │                                                                │   │
│   │   ┌────────────────────────────────────────────────────────┐   │   │
│   │   │ #Cluster / #Node (Compute Target Platform / Host)      │   │   │
│   │   │                                                        │   │   │
│   │   │   clusterName: "edge-node-01"                          │   │   │
│   │   │   environment: "production"                            │   │   │
│   │   │                                                        │   │   │
│   │   │   ┌────────────────────────────────────────────────┐   │   │   │
│   │   │   │ #App (Workload Service / Pod / Compose Container)│   │   │   │
│   │   │   │                                                │   │   │   │
│   │   │   │   appName:     "powerdns"                          │   │   │   │
│   │   │   │   values:      { replicas: 2, port: 53 }       │   │   │   │
│   │   │   └────────────────────────────────────────────────┘   │   │   │
│   │   └────────────────────────────────────────────────────────┘   │   │
│   └────────────────────────────────────────────────────────────────┘   │
└────────────────────────────────────────────────────────────────────────┘
```

### 1. Natural Instance Naming via Topology Keys
The dictionary key in the topology **is** the canonical instance name:

```cue
topology: {
  aws: {                             // <-- Location Instance: "aws" (Cloud Provider / Region)
    "us-east-1": {                   // <-- Cluster / Region Instance: "us-east-1"
      apps: {
        "web-primary": {             // <-- App Runtime Instance: "web-primary"
          appName: "web-app"         // <-- Base Package / Stack Service: "web-app"
          values: replicas: 3
        }
        "web-secondary": {           // <-- App Runtime Instance: "web-secondary"
          appName: "web-app"
          values: replicas: 1
        }
      }
    }
  }
}
```

### 2. Multi-Region & Network Peerings (`locationRefs`)
For Transit Gateways, DirectConnects, NetBird VPN meshes, and cross-region interconnects, a `#Location` can reference multiple peer locations:

```text
┌──────────────────────────────────────┐       ┌──────────────────────────────────────┐
│  Location: cloud.aws["us-east-1"]    │       │  Location: cloud.aws["us-west-2"]    │
└──────────────────┬───────────────────┘       └──────────────────┬───────────────────┘
                   │                                              │
                   └──────────────────────┬───────────────────────┘
                                          ▼
                       ┌───────────────────────────────────────┐
                       │  Location: cloud.aws["tgw-mesh"]      │
                       │  locationRefs: [                      │
                       │    "cloud.aws.us-east-1",             │
                       │    "cloud.aws.us-west-2"              │
                       │  ]                                    │
                       └───────────────────────────────────────┘
```

### 3. Schema Primitives at a Glance

| Primitive | Role | Responsibilities & Mappings |
|---|---|---|
| **`#Topology`** | Root graph | Top-level entrypoint, global `platform` defaults, environment context. |
| **`#Location`** | Geographic / Provider boundary | Cloud regions (AWS/GCP), datacenters, edge sites, `locationRefs` peerings. |
| **`#Cluster`** | Compute target | Kubernetes cluster, Docker Compose host, VM group, edge node. |
| **`#App`** | Workload intent | Service definitions, image/tag, ports, storage, replicas, Helm/Compose `values`. |

---

## 🔌 Multi-Engine Adapters & Lifecycle Pipeline

Adapters transform evaluated MXC parameters into native input formats for your target execution tool (see [Target Deployment Engines](#-target-deployment-engines) and [4-Stage Lifecycle Pipeline](#4-stage-lifecycle-pipeline)):

```text
                      ┌────────────────────────────────────────┐
                      │ just mxc::export [<app>] --adapters <p>│
                      │ just mxc::flux::diff [<app>]           │
                      │ just mxc::flux::apply <app> [--now]    │
                      │ just mxc::flux::release <app> <t> <reg>│
                      └──────────────────┬─────────────────────┘
                                         │
                       CUE evaluates adapter for build
                                         │
             Adapters                    │
             ┌───────────────────────────┼───────────────────────────┬─────────── ... ───────────┐
             ▼                           ▼                           ▼                           ▼
     ┌───────────────┐           ┌───────────────┐           ┌───────────────┐           ┌───────────────┐
     │    kluctl     │           │   kustomize   │           │docker-compose │           │   terraform   │
     └───────┬───────┘           └───────┬───────┘           └───────┬───────┘           └───────┬───────┘
             │                           │                           │                           │
      kluctl deploy ...        kubectl apply -k ...        docker compose up           tofu / terraform
                                                                                       apply ...
```


---

## ✨ Core Features & Advanced Capabilities

### 📦 OCI Packaging Specification & The Universal Artifact Plane

#### 🌐 Why OCI Fits Modern Infrastructure Architecture
Modern enterprise platforms converge on **OCI Registries & Artifactory repositories** as the single universal storage, versioning, and distribution plane for all digital assets across infrastructure:
* 📦 **Container Images & Pod Specs**
* 🧠 **LLM Models & AI Weights** (vLLM, Ollama layers)
* 📊 **Data Artifacts & Learned Datasets**
* ⚙️ **CUE / MXC Configuration Modules & Stacks** (`github.com/epcim/mxc`, `mxc-library`)
* ⛵ **Helm Charts & Kustomize Packages**
* 📜 **OpenAPI / JSON Schemas & CRD Specifications**
* 📚 **Software Library Artifacts & Language Modules**

By publishing configurations as versioned CUE OCI modules, MXC treats configuration code as first-class versioned artifacts alongside container images, AI models, and Helm charts — turning central artifact registries into the single source of truth for modern platform engineering.

#### 🛠️ MXC Reference Module & Packaging Standard
MXC is published as a versioned, standard CUE OCI module (`github.com/epcim/mxc`) hosted on GHCR (`ghcr.io/epcim/mxc`). 

MXC ships the core compiler engine, base schemas, platform adapters, and `mxc.just` task runner as a **working reference implementation and open packaging specification**:
* **Base Reference Distribution**: Ships core CUE schemas (`schema/`), platform adapters (`adapters/`), and execution task module (`mxc.just`).
* **Use As-Is or Build Your Own**: Teams can consume MXC directly as an upstream dependency (`cue mod get`), extend it with their own custom schemas and adapters in private OCI modules, or contribute ideas and stack examples back to the community ecosystem.
* **Standardized OCI Task Workflows**: Built-in `just mxc::packages::package` and `just mxc::packages::publish` tasks provide automated dry-runs, validation, and publication pipelines for packaging any CUE module into OCI registries.
* **Strict Self-Containment**: Enforces zero symbolic links and zero relative parent traversals (`../`), guaranteeing clean execution in isolated CI runner containers or air-gapped environments.
* **Clean Module Import Paths**: All platform primitives and adapters are imported cleanly through canonical module paths (`import "github.com/epcim/mxc/schema/mxc"` for the model, `import "github.com/epcim/mxc/schema"` for the base).

### 🔄 Dependency Management & Upstream Includes
MXC provides a comprehensive suite of dependency management tools to synchronize, update, and vendor external CUE modules and platform manifests:
* **OCI Dependency Updates**: `just mxc::packages::update` fetches and vendors the latest OCI package versions into `cue.mod/pkg/`.
* **Git & Local Vendoring**: `vendir.yml` can reference local repositories or branches directly, so live development needs no registry publication; `just mxc::vendir-init` scaffolds the config and `just mxc::vendir-sync` syncs the vendor directories.
* **Declarative Manifest Sync**: Integrated `vendir` support (`just mxc::vendir-sync`) synchronizes external vendor directories driven by `vendir.yml`.

### 🎨 The Hybrid Schema Model
MXC bridges developer intent with platform provider realities through a three-layer hybrid schema design:
1. **Intent-Based Core**: Workload requirements (`appName`, `image`, `ports`, `storage`, `expose`) are modeled as pristine, abstract CUE definitions.
2. **Upstream Direct Schemas**: Native upstream specifications (such as Kustomize `#Kustomization` in `schema/external/kustomize.cue` or Docker Compose in `cue.dev/x/`) are embedded directly into CUE, allowing native JSON patches and upstream resource inclusion without wrapper abstractions.
3. **Escape-Hatch Passthroughs**: Provider-specific custom objects (e.g., Mirantis K0rdent `k0rdent`, raw Kustomize `patches`, or custom Kubernetes `overlays`) pass through natively with zero loss of feature fidelity.

### 🛡️ Upstream Chart & CRD Schema Vendoring
To prevent parameter drift and catch syntax or configuration errors before any manifests are generated or deployed, MXC supports **Catalog-Driven Upstream Schema Vendoring**:
* **Declarative Schema Index**: External CRDs, OpenAPI specs, and Helm chart schemas are registered declaratively in `schema/external/index.cue` and stack catalogs (`schema/catalog.cue`).
* **Automatic Compilation**: Upstream `values.schema.json` and CRD definitions are compiled into native CUE type contracts (`#ValuesSchema`).
* **Compile-Time Typo Protection**: Unifying `#ValuesSchema` with an application's `values` or `context` field instantly halts compilation if an invalid or mistyped key is introduced.

#### 💡 Example: Typo Protection in Action
If you introduce a typo (such as setting `installCRD_typo: false` instead of `installCRDs: false`) inside `cert-manager.cue`:

```cue
// The vendored chart contract, as imported into the app's package. Only
// `installCRDs` exists, so the typo below cannot unify.
#ValuesSchema: close({
    installCRDs:  *true | bool
    replicaCount: *1 | int
})

context: #ValuesSchema & {
    installCRD_typo: false   // ✗ field not allowed
}
```

Running `just mxc::test::all` or `cue vet` instantly blocks compilation:

```text
#CertManager.context.installCRD_typo: field not allowed:
    ./cue.mod/pkg/github.com/epcim/mxc/schema/mxc/app.cue:52:5
    ./stacks/infra/cert-manager/cert-manager.cue:27:3
```

This guarantees offline, type-safe validations against official upstream chart constraints in milliseconds!

### 🧩 Pure CUE-Defined Kustomize Overlays
For workloads requiring auxiliary Kubernetes resources (such as Traefik `Middleware`, `IngressRoute`, or custom secrets), MXC supports native CUE overlays (`kustomize.overlays`):
* **Zero-Jinja Safety**: Auxiliary Kubernetes API manifests are authored as pure CUE structs inside the application file, eliminating fragile string interpolation and runtime template errors.
* **Type-Safe Serialization**: The adapter projects these CUE values directly into multi-document YAML (`overlays/mxc-overlays.yaml`) and automatically includes them in the rendered Kustomize resource pipeline.

### 📐 Scoped Sizing Flavors & Self-Unifying Merges
MXC supports multi-tier resource sizing defaults (`"nano"`, `"small"`, `"medium"`, `"large"`, `"xlarge"`) without inflating the central parameters compiler:
* **Scoped Local Flavor Maps**: Each application package defines its own private `_flavor` map matching its native configuration structure.
* **CUE Struct-Alias Unification**: Using CUE's struct-alias pattern (`S=schema.#AppCore & { ... _flavor[S.flavor] }`), the workload dynamically unifies itself with the selected sizing profile at evaluation time.

### 🌐 Network Topology & IPAM Schema (`#Network`)
Physical network topology, CIDRs, VLANs, and VIP (Virtual IP) pools are strictly governed by the `#Network` facet schema (`schema/mxc/cluster.cue`):
* **NetBox Identity (minimalist repo form)**: the `#Network` definitions **are** NetBox IPAM data, documented in the repo in minimalist form. NetBox can be the source feeding cluster/location networking — and later, adapters (or other means) export from CUE to upload the data back into NetBox itself.
* **IDE Autocompletion**: Auto-generated into `docs/generated-schema/vars-net.schema.json` via `just mxc::schema-sync` for native editor diagnostics.

### 🗺️ Multi-Cluster & Multi-Cloud Fleet Topology (`#Topology` & `#Location`)
MXC scales from single homelab instances to global multi-region cloud fleets (AWS, GCP) and edge sites:
* **Recursive Location Graph**: `#Topology` -> `#Location` -> `#Cluster` -> `#App`.
* **Cross-Cloud Virtual Peerings**: `#Location` blocks use `locationRefs` to peer subnets and VPCs across cloud providers purely through logical intent projections.

### 🔌 Multi-Adapter Pipelines & Polymorphic Context
MXC decouples workload configuration from rendering tools (Kluctl, Kustomize, Helm, ArgoCD, K0rdent, Terraform):
* **Engine blocks, not an adapter selector**: an app declares the engines it can feed with
  an `engine:` block (`flux: {...}` for Flux, `kluctl: {...}` for the kluctl plane). There
  is no `adapter:` field: the engine is chosen by the block you fill, and declaring both is
  allowed because each plane reads its own.
* **Polymorphic Context**: Application parameters (`context`) are validated against chart-specific `contextSchema` / `valuesSchema` contracts, while adapters handle execution scaffolding uniformly.

---

## 🚀 Quick Start Guide for \#Cluster usage for K8s deployments

This section highlighs practical usage in specific area (k8s cluster deployment). This is one of the possible usage alternatives the MXC project offers.

### Prerequisites
Ensure you have the following installed on your developer machine:
* [CUE Compiler](https://cuelang.org/) (**v0.17.0+** — the recipes invoke
  `cue -C <dir>` and rely on v0.17 disjunction semantics; an older CLI fails
  with `unknown shorthand flag: 'C' in -C`, e.g. `just mxc::apps` prints only
  the table header)
* [Just Task Runner](https://github.com/casey/just)
* [yq](https://github.com/mikefarah/yq) (**v4, mikefarah — NOT python-yq/kislyak**)
  & [jq](https://github.com/jqlang/jq). The recipes call `yq -P` (pretty
  print); python-yq forwards the flag to jq and fails with
  `jq: Unknown option -P`, and the export then writes payload files that
  contain only `---` separators with empty document bodies — re-export after
  fixing yq, never commit that state.

Install the pinned version with `go install cuelang.org/go/cmd/cue@v0.17.0`.

---

## 🏛️ Architecture & Core Components

```text
mxc/
├── module/             # Publishable github.com/epcim/mxc CUE module
│   ├── cue.mod/        # CUE module metadata
│   ├── schema/         # Compiler rules (#App, #Cluster, #Defaults, #Topology)
│   │   ├── mxc/        # Reference profile & facets (#ImageSpec, #KubeSpec, #DefaultsMxc,
│   │   │               #App, #Cluster, #Topology)
│   │   │   └── runtimes/  # Target runtime domains (k8s, compose, aws, k0rdent)
│   │   ├── catalog/    # Software catalog schemas
│   │   ├── secrets/    # Secret contracts (infisical, kubernetes, vault)
│   │   └── external/   # Upstream schemas (Flux, Kustomize, Helm, CRDs)
│   └── adapters/       # Kluctl, Helm, Kustomize, ArgoCD and catalog adapters
├── docs/               # Platform documentation & slideshows
├── examples/           # Consumer examples, not included in OCI
└── test/               # Integration tests (including Docker Compose validation)
```

### Standalone Mode vs. Library Mode

#### 🟢 Standalone Mode (`mxc` only)
Standard configurations compile, validate, and render using **only the files inside this directory**. This ensures the compiler can run offline, in air-gapped environments, or on simple clusters without downloading external library submodules.

#### 🔵 Package Mode (`mxc` + published packages)
A package author publishes complete `#App` packages — schema, adapters, values — under their
own namespace (`github.com/<owner>/mxc-<domain>`, or an OCI tag). Consumers import them and
unify their deltas over them; `mxc` itself provides only the engine, the primitives and the
adapter contracts. No central catalog sits in between, and a package is never a skeleton
that needs values bolted on: it is what the author actually deploys.

---

## 🌐 Target Deployment Engines

MXC separates the abstract logical definition of a workload from the physical engine that executes it. Target platforms are defined via `#Defaults`:

```text
                                  ┌────────────────────────┐
                                  │   #App / #App       │
                                  │  Abstract Workload Spec│
                                  └───────────┬────────────┘
                                              │
                                   Evaluated by Platform
                                              │
             ┌────────────────────────────────┼────────────────────────────────┐
             ▼                                ▼                                ▼
   ┌──────────────────┐             ┌──────────────────┐             ┌──────────────────┐
   │ runtimes.#K8s    │             │ runtimes.#Compose│             │ runtimes.#Aws    │
   │  Kubernetes      │             │  Docker Compose  │             │   Cloud / IaC    │
   └─────────┬────────┘             └─────────┬────────┘             └─────────┬────────┘
             │                                │                                │
     Kluctl / Helm /                  docker-compose.yml              Terraform / OpenTofu
     Kustomize / ArgoCD              Validated via cue.dev           Variable Maps & State
```

### Supported Runtime Targets

1. ☸️ **Kubernetes (`runtimes.#K8s`, `schema/mxc/runtimes/k8s.cue`)**:
   - Generates production manifests for Kluctl, Helm, Kustomize, ArgoCD, or Mirantis K0rdent.
   - Enforces storage classes, ingress classes, network policies, and rollout restart cronjobs natively.

2. 🐳 **Docker Compose (`runtimes.#Compose`, `schema/mxc/runtimes/compose.cue`)**:
   - Target standalone hosts, edge instances, or local containerized development environments.
   - Validated directly against the official `cue.dev/x/dockercompose` schema during
     `just mxc::test::all`.
   - Exports clean, production-ready `docker-compose.yml` manifests.

3. ☁️ **Cloud Infrastructure & IaC (`runtimes.#Aws`, `runtimes.#K0rdent`)**:
   - Generates input variable maps for Terraform / OpenTofu, Cluster API, and AWS VPC/EKS deployments.

4. 🖥️ **Bare-Metal & Virtual Machines**:
   - Generates hypervisor configs for Proxmox and node bootstrap specs for Talos OS, backed by NetBox IPAM data.

---

## 🛠️ Usage Instructions & 4-Stage Lifecycle

All commands use the unified `just` task namespace:

### 4-Stage Lifecycle Pipeline

MXC structures deployments into 4 explicit stages:

```
┌─────────────┐       ┌─────────────┐       ┌─────────────┐       ┌─────────────┐
│ 1. export   │  ──▶  │ 2. build    │  ──▶  │ 3. diff     │  ──▶  │ 4. run      │
│ (vars.yml)  │       │ (manifests) │       │ (preview)   │       │ (execution) │
└─────────────┘       └─────────────┘       └─────────────┘       └─────────────┘
```

The stages below map one-to-one onto the Flux plane recipes: `export` compiles CUE, the engine renders in-cluster, and `flux::diff` / `flux::apply` run Server-Side Apply against the live cluster.


#### Stage 1: Export (`export`)
Compiles high-level CUE application models, merges them with cluster overrides, and serializes the per-app manifests for the selected plane into `.mxc/<plane>/apps/<ns>/<app>/`:
```bash
just mxc::export [<app>] --adapters <plane> -d <cluster>
# Examples:
just mxc::export -d mxc-clusters/cluster-home              # all apps
just mxc::export infisical -d mxc-clusters/cluster-home    # one app (package name, appKey, appName, or <category>/<appKey>)
```
Adapter selection: `--adapters <name[,name...]>` > `MXC_ADAPTERS` environment variable > default `flux`.

**Here the concept of MXC end!** The rest is up to you. Your platform. Your CICD  or DevOps team.
In the enterprise deployment and production deployment we do replace these with single (golang based tool) that seamlessly integrate with our CICD (ie ArgoCD plugin).

#### Stage 2: Build (engine-owned)

In the Flux plane the build step is engine-owned: `helm-controller` renders the chart in-cluster from the exported `HelmRelease`. There is no offline `.build/` cache. `just mxc::flux::init` bootstraps the engine (root components and sync); `kubectl kustomize mxc-clusters/<cluster>` validates local Kustomize rendering.

#### Stage 3: Diff (`flux::diff`)
Local-change preview (AD-044): `flux diff kustomization flux-system -n flux-system --path <cluster dir>` reads the live root Kustomization, builds the LOCAL directory in its place, dry-run applies it server-side, and prints the object diff against the cluster. An app argument only refreshes that app's export first; the preview always covers the whole tree. Requires flux CLI >= 2.10.
```bash
just mxc::flux::diff [<app>] -d <cluster>
# Examples:
just mxc::flux::diff -d mxc-clusters/cluster-home             # whole tree
just mxc::flux::diff infisical -d mxc-clusters/cluster-home    # refresh one app, whole-tree preview
```
Scope: applied objects (HelmRelease specs, namespaces, RBAC). Charts are rendered by helm-controller at reconcile — flux (2.10) has no helm-release render diff, so rendered chart resources are not previewable this way. The kubectl SSA diff of the exported files is `mxc::flux::diff-cr`; SOPS secrets appear encrypted (kustomize-controller decrypts at reconcile).

#### Stage 4: Run (`flux::apply` / `flux::release`)
Applies the exported manifests via Server-Side Apply. The standard path is GitOps: commit, push, Flux reconciles. For immediate local deploys:
```bash
just mxc::flux::apply <app> -d <cluster>          # apply already-exported manifests
just mxc::flux::apply <app> --now -d <cluster>    # fresh export + SSA + reconcile trigger
just mxc::flux::release <app> <tag> <registry> -d <cluster>   # OCI artifact per app
```

---

### 🎯 App & Cluster Selection

Every recipe selects the cluster the same way: `-d/--dest <cluster>` > `MXC_TARGET` environment variable > run from inside a cluster directory. The first positional is the application selector:

* `just mxc::flux::diff infisical -d mxc-clusters/cluster-home` ➔ bare app name
* `just mxc::flux::diff cicd/renovate -d mxc-clusters/cluster-home` ➔ `<category>/<appKey>`
* `just mxc::flux::diff -d mxc-clusters/cluster-home` ➔ no app: root + all apps

```bash
# App selectors resolve through the app index:
just mxc::export infisical -d mxc-clusters/cluster-home    # package name, appKey, or appName
just mxc::show infisical -d mxc-clusters/cluster-home     # rendered app data
```

---

### Manifest Inspection & Cluster Catalog

#### Inspect Rendered Manifests (`show`)
Inspects generated manifests in `.build/` with syntax highlighting (`bat` / `cat`):
```bash
just mxc::show [<app>] -d <cluster>  # Present the rendered app data (parameters, FQDN, values)
```

#### Service Discovery & Catalog
```bash
just mxc::list -d <cluster>           # List active services in the cluster
just mxc::list-services -d <cluster>  # List service names and resolved DNS/FQDN endpoints
just mxc::show-catalog -d <cluster>  # Export complete flat service catalog to stdout
```

#### Schema Validation & IDE Schemas
```bash
just mxc::test::all                   # Run type-safety and Docker Compose validations
just mxc::schema-sync                 # Generate JSON Schema files for IDE autocompletion
```

---

## 📁 Example Setup Walkthrough

The companion [**`cluster-bootstrap-mxc`**](demo/cluster-bootstrap-mxc/) folder represents a fully-formed environment driving deployment logic from CUE.

### How an application is defined:
Applications are authored declaratively inside your environment's `apps.cue` sheet:

```cue
package apps

apps: hajimari: {
    appName: "hajimari"
    image: {
        repository: "ghcr.io/tobiasboothe/hajimari"
        tag:        "v1.0.0"
    }
    ports: http: port: 80
    expose: http: target: "ingress"
    


    // Embed type-safe, compile-time-validated custom resource overlays directly
    kustomize: {
        overlays: [
            {
                apiVersion: "traefik.io/v1alpha1"
                kind:       "Middleware"
                metadata: name: "hajimari-headers"
                spec: headers: {
                    browserXssFilter: true
                }
            }
        ]
    }
}
```

### 🔌 Engine Selection: one block per engine

There is no `adapter:` field. An application feeds the engine whose block it declares, and
the adapter that owns that block renders it. Declaring both is valid and useful during a
migration window: the Flux adapter exports `flux:`, the kluctl adapter exports `kluctl:`,
and each output is independent.

```cue
apps: webapp: {
    appName: "webapp"
    values: replicas: 3

    // Flux plane: a HelmRelease rendered from the same values
    flux: helmChart: {
        chart:   "hajimari"
        repoURL: "https://hajimari.io"
        version: "2.0.2"
    }

    // kluctl plane: the bootstrap/recovery path, applied by `kluctl` itself
    kluctl: helmChart: {
        chart:   "hajimari"
        repoURL: "https://hajimari.io"
        version: "2.0.2"
    }
}
```

**One engine owns an object at runtime.** Both blocks describe the *same* Kubernetes object,
so only one engine may apply it. The collision is real and visible: a `kluctl` deploy over a
Flux-managed release fails with

```text
Deployment/zone-service/traefik: conflict with "helm-controller".
Field '.spec.minReadySeconds' not found in remote object
```

Keeping both blocks is therefore a bootstrap convenience (kluctl installs, Flux adopts),
not a permanent double-management. Chart, repository and version live under the engine
block because they are engine inputs, not app identity.

---|---|---|
| `schema.#BaseProjection` | one `#Cluster` (its `apps` inventory plus cluster globals) | the cluster-wide view a projection iterates |
| `schema.#BaseAppAdapter` | one `#App` plus `#ClusterFacet` (name, environment, domain, defaults, env) | a per-app adapter never needs the app inventory |

That split is AD-042 and it is a performance decision: passing the whole `#Cluster` into
every app adapter made each app re-unify the full inventory, so a single-app export cost
grew with the number of apps in the cluster. The facet carries only the cluster-level
context an app can actually read.

* **Standard projections** (`flux`, `kluctl`, `helm`, `kustomize`, `argocd`, `catalog`,
  `servicecard`) iterate `cluster.apps`, group by category, and render every app.
  Applicability stays adapter-owned: an app without the matching block renders nothing.
* **Custom projections** replace the loop, not the contract: reuse `#BaseAppAdapter` and
  feed it a `spec`/`cluster` pair from wherever your topology keeps its instances.

  ```cue
  import (
      "github.com/epcim/mxc/schema"
      adp_kustomize "github.com/epcim/mxc/adapters/kustomize"
  )

  #MyProjection: P=schema.#BaseProjection & {
      apps: {
          for catKey, catApps in P.cluster.apps {
              for appKey, appSpec in catApps {
                  "\(appSpec.appName)": (adp_kustomize.#AppAdapter & {
                      spec: appSpec
                      cluster: {
                          clusterName: P.cluster.clusterName
                          environment: P.cluster.environment
                      }
                  }).output
              }
          }
      }
  }
  ```

---

## 🔄 Schema Migrations

MXC provides a standalone migration runner for updating user CUE configurations between schema versions:

```bash
# List all available migration steps
just -f module/migrations/migrate.just migrate-list

# Preview migrations on a target directory (dry-run)
just -f module/migrations/migrate.just migrate --dry-run [TARGET_PATH]

# Apply all migrations to a target directory (or single .cue file)
just -f module/migrations/migrate.just migrate [TARGET_PATH]

# Apply a specific migration step
just -f module/migrations/migrate.just migrate --migration 0001 [TARGET_PATH]
```
---

## 🔒 Future-Proof OCI Portability

To support publishing and pulling both `mxc` and `mxc-library` as separate, independent **OCI artifacts** in the future, we enforce **strict self-containment**:
* **No Symlinks**: Directory symbolic links are not used to avoid broken links during extracted OCI runs.
* **No Path Traversal**: Code and manifests never use relative parent traversal paths (`../some/path`).
* **Clean Module Boundaries**: All active logical schemas are shared and resolved cleanly via standard CUE import boundaries (`github.com/epcim/mxc/...`).

See [`docs/oci-publishing.md`](docs/oci-publishing.md) for the validated GHCR
dry-run, publication, and clean-consumer workflow.

---

## 🔭 Related Projects — Complements, Not Competitors

MXC is a compiler; these projects render, deploy, and run. Each is a potential consumer of MXC's output (a plane in the adapter model) — not a rival. How MXC complements each:

| Project | What it is | How MXC complements it |
|---|---|---|
| [timoni](https://github.com/stefanprodan/timoni) | CUE + OCI render/apply engine (Go binary, server-side apply) — MXC's closest cousin | MXC compiles the estate and emits `bundle.cue` with fully-resolved values (IPAM, defaults, FQDNs baked in); timoni renders and applies. |
| [KubeVela](https://github.com/kubevela/kubevela) | OAM application-delivery control plane with CUE definitions (components, traits, workflows, policies) | MXC generates CUE ComponentDefinitions from stacks and projects `#App` instances to Application CRs; KubeVela supplies the runtime delivery MXC deliberately has not built. |
| [K0rdent](https://github.com/k0rdent) | Mirantis fleet management: CAPI ClusterDeployments, Helm ServiceTemplates, MultiClusterService | MXC projects MultiClusterService specs and validates against Mirantis upstream schemas; k0rdent owns cluster lifecycle. |
| Crossplane | Control plane for cloud resources as Kubernetes APIs | Adjacent: it *manages* infrastructure; MXC compiles the parameters that feed both it and the app engines. Neither replaces the other. |
| Cuestomize | KRM post-render policy checking in CUE | The gold standard for auditing rendered YAML before apply — a natural future gate for MXC output. |

Full evaluation — verdicts, head-to-heads, and `#App` integration sketches: [docs/engine-comparison.md](docs/engine-comparison.md).

## 🧩 Possible Integrations (with short examples)

MXC compiles; these consume. Every integration is a **plane** — the same `files` output contract for all of them. Verdicts below are PoC-verified ([docs/poc-reports.md](docs/poc-reports.md)); details in [docs/engine-comparison.md](docs/engine-comparison.md).

### timoni — deploy plane (PoC-verified)

MXC compiles the app tree and emits a **`bundle.cue`** with fully-resolved values; timoni renders and applies (SSA, prune, drift exit-codes). Local modules via `file://` work offline — no registry needed for dev.

```cue
// #App engine block (AD-028/042 — engine-owned coordinates)
web: mxc.#App & {
    timoni: {
        name:    "web"                             // bundle instance ownership key
        module:  "oci://ghcr.io/acme/modules/web"   // file://… for local dev
        version: "1.2.3"                            // pin version+digest — never floating
    }
}
```

```cue
// emitted per cluster: bundle.cue — values fully resolved (IPAM, defaults, FQDNs baked in)
bundle: instances: web: {
    module:    url: "file://modules/web"
    namespace: "web"
    values: {
        image:    {repository: "nginx", tag: "1.41.0", digest: "sha256:…"}
        replicas: 2
        service:  port: 8080
    }
}
```

PoC rule: always emit the **full image triple** (repository+tag+digest) — tag-only overrides silently pair with the module's stale default digest.

### KubeVela — runtime delivery plane + definition factory

MXC generates CUE **definitions** from stacks and projects `#App` instances to Application CRs; KubeVela supplies the runtime semantics (rollout, suspend, notification, multi-cluster policies) MXC deliberately never builds.

```cue
// stack → ComponentDefinition (generated once; the platform team curates)
parameter: {              // the stack's contextSchema becomes the parameter block
    replicas: *1 | int
    image:   string
}
output: deployment: {…}   // the projection CUE becomes the output template
```

```yaml
# emitted per app: Application CR (traits from expose/flavor, policies from #Topology)
apiVersion: core.oam.dev/v1beta1
kind: Application
spec:
  components:
    - type: mxc-web
      properties: {image: "nginx:1.41.0", replicas: 2}
```

Note (PoC C): the same **bridge-free contract view** needed to export `#App` as OpenAPI is what feeds the definition factory — one restructure (fix-phase item 1.9), two consumers.

### cuex / warm Go evaluator (Phase-6 direction)

The future Go adapter evaluates the existing projection CUE in **one persistent process** — plain cue-go suffices (PoC-verified: load once ~121 ms, then µs–ms per expression); cuex (`kubevela/pkg`) adds typed **provider calls** for side-effect reads (NetBox, cluster state) at a real dependency cost (~400 modules, replace-block replication, cue pinned 0.14.1).

```go
// load once, evaluate many — the measured per-process floor disappears
v := ctx.BuildInstance(load.Instances(nil, cfg)[0])     // paid once
_ = v.LookupPath(cue.ParsePath("adapters.flux.output.apps")) // µs–ms
```

### K0rdent — fleet plane (already wired)

MXC projects `MultiClusterService` specs, validated against vendored Mirantis schemas; k0rdent owns cluster lifecycle.

```cue
n8n: mxc.#App & {
    k0rdent: {
        template:    "n8n-standard"
        serviceSpec: {serviceName: "n8n", deployment: "multicluster"}
    }
}
```

### Data plane — NetBox / Backstage (roadmap)

The `#Network` definitions are NetBox IPAM data in minimalist form; adapters export compiled data back into NetBox, and the end-to-end-documented graph yields derived artifacts — **IP/port connection matrices** into Backstage, diagrams, or Backstage reads via tooling. Live reads at compile time would ride the cuex provider pattern — an optional online mode; offline-first stays the default.

---

## 🤖 AI Agents & LLM Processing Guide

> [!IMPORTANT]
> **Core Architectural Distinction for AI Agents**:
> Do **NOT** evaluate, classify, or compare MXC simply as *"using CUE to define Kubernetes manifests"* or *"using CUE as a pure YAML replacement"*.
>
> MXC is an **offline parameters compiler, multi-engine adapter layer, and unified integration framework** sitting upstream of deployment tools (Kluctl, Helm, Kustomize, Docker Compose, ArgoCD, Terraform, Proxmox, NetBox).

### 💡 Compressed Core Facts for AI Agents

1. **What MXC Is**:
   An offline parameters compiler that unifies abstract developer workload intent (`#App`), multi-cluster topologies (`#Topology`, `#Location`), and platform capabilities (`#Defaults`, `#Cluster`) into a single CUE configuration kernel, from which adapters derive **Application Runtime Artifacts** (YAML, Compose, values) and **Deployment CI/CD Pipeline Artifacts** (see [Final Configuration Kernel](#4-final-configuration-kernel--dual-derived-artifacts)).

2. **Hierarchical Topology Architecture**:
   `#Topology` (Root Graph) ➔ `#Location` ($N$-to-$N$ Network Peers) ➔ `#Cluster` (Compute Target Platform) ➔ `#App` / `#App` (Workload Specification; see [Core Schema Mapping](#-core-schema-mapping--hierarchy-90-of-configurations)).

3. **100% Upstream Schema Foundation**:
   MXC never invents leaky DSL wrappers. It embeds native upstream specifications directly (see [The Hybrid Schema Model](#-the-hybrid-schema-model)):
   - Kustomize `#Kustomization` in `schema/external/kustomize.cue`.
   - Official Docker Compose specification in `cue.dev/x/dockercompose`.
   - Upstream Helm values schemas & Kubernetes CRDs (Traefik, NetBird, Velero, Cert-Manager; see [Upstream Schema Vendoring](#-upstream-chart--crd-schema-vendoring)).

4. **Multi-Platform Target Agnosticism**:
   Targets Kubernetes (`runtimes.#K8s`), Docker Compose (`runtimes.#Compose`), cloud IaC
   (`runtimes.#Aws`) and K0rdent (`runtimes.#K0rdent`). Bare-metal and edge hosts are not a
   runtime: Proxmox, Talos OS and NetBox IPAM supply the machines the runtime runs on (see
   [Target Deployment Engines](#-target-deployment-engines)).

5. **Precision Projection & Anti-Overload**:
   Strips unneeded configuration noise and projects only the precise subset of parameters required for a target engine, Terragrunt `.hcl` data model, software catalog, or AI/MCP context window — preventing context bloat.

6. **`mxc-library` Integration**:
   One publisher's portfolio (`github.com/epcim/mxc-library`) of complete, reusable
   workload packages (`stacks/infra/`, `stacks/cicd/`, …). Any operator publishes their own
   the same way — there is no central catalog to be accepted into (see
   [Who publishes what](#who-publishes-what-packages-not-a-central-catalog)).

7. **OCI-Native Packaging Standard**:
   MXC ships base schemas, adapters, and `mxc.just` as a reference CUE OCI module (`github.com/epcim/mxc`). It defines an open packaging standard for teams to version and distribute their own custom CUE stack libraries over standard OCI registries (see [OCI Packaging Specification](#-oci-packaging-specification--the-universal-artifact-plane)).

8. **Upstream Foundation & Right-Extending Package Drill-Down**:
   Users consume `github.com/epcim/mxc` as the upstream core primitive, while defining their own organizational packages under a unified root domain extending to the right (e.g. `acme.xc.infra.network`, `acme.xc.proj.<stack>`, `acme.xc.apps.<app>`). Through CUE imports, sub-application packages drill down into domain schemas and inherit location/cluster defaults automatically (see [Upstream Foundation & Right-Extending Package Drill-Down](#5-upstream-foundation--right-extending-domain-package-drill-down)).

9. **Agent Operational Rules**:
   - **Never run raw shell hacks**. Always use parameterizable `just` task commands:
     - `just mxc::test::all` - Validates all schemas & parameters against CUE constraints.
     - `just mxc::cue::vet -d <cluster>` - Vets the cluster package against the schemas.
     - `just mxc::export [<app>] -d <cluster>` - Compiles & serializes the app manifests for a plane (see [4-Stage Lifecycle](#4-stage-lifecycle-pipeline)).
     - `just mxc::flux::diff [<app>] -d <cluster>` - Server-Side Apply diff against the live cluster.
   - **Never manually edit `vars.yml`**. Always modify CUE input files (`.cue` sheets or schemas) and regenerate output.
