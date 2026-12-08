# Flux 2.x GitOps Deployment Example with MXC

This example shows a **Flux 2.x** cluster model built with **Model-X
Configuration (MXC)**: CUE describes the cluster and its workloads, the Flux
adapter projects each workload into native Flux objects, and Flux reconciles the
result from Git.

The demo exists to show the *layout*, so it stays small: four workloads, one
namespace each, and the deployment shape hand-written rather than generated.

---

## 🎯 Architecture

* **CUE model:** cluster topology (`mxc.cue`) and workloads (`apps.cue`).
* **The engine block is the plane (AD-041).** A workload declares `flux:` and/or
  `kluctl:`; that block — not a field called `adapter` — decides which engine
  renders it. There is no neutral chart key either: the block owns its own chart
  coordinates, so Flux reads `flux.helmChart` and never `kluctl.*`.
* **Flux adapter (`adapters/flux`):** projects each `flux` app into native CRDs:
  * `helm.toolkit.fluxcd.io/v2` (`HelmRelease`) when the app has chart
    coordinates or the app-template values schema,
  * `kustomize.toolkit.fluxcd.io/v1` (`Kustomization`) when the app has only a
    kustomize payload,
  * one `HelmRepository` per chart and one `Namespace` per namespace, shared by
    every app in that namespace.
* **Two stages** in `gotk-sync.yaml`: the root Kustomization and the
  `flux-system-crds` stage it depends on.
* **In-cluster SOPS decryption:** `kustomize-controller` decrypts with the
  `sops-age-key` secret in `flux-system`.

---

## 📁 File Structure

```text
cluster-flux/
├── cue.mod/            # CUE module definition and vendored mxc module
├── vendir.yml          # vendir sync of the mxc module (../../module)
├── mxc.cue             # Cluster: name, environment, defaults, network
├── apps.cue            # Workloads; the engine block picks the plane
├── bind.cue            # The Flux binding, as a committed example (not deployed)
├── check.cue           # The demo's own gate: `cue vet` proves the projection
├── gotk-sync.yaml      # Root Kustomization + `flux-system-crds` stage
├── kustomization.yaml  # Bootstrap entrypoint: `kubectl apply -k .`
├── crds/               # Stage 0 CRDs (empty here: nothing types a CR yet)
└── README.md
```

The rendered payload (`.mxc/flux/apps/`) is generated, not committed in this
demo: `just mxc::export -d mxc/demo/cluster-flux` writes it. A real cluster
commits it, because Flux reads the committed files.

---

## 🚀 Workflows

### 1. Validate the model and the projection

```bash
cue -C mxc/demo/cluster-flux vet -c ./...
```

`check.cue` binds each expectation to the value the adapter rendered, so this one
command proves the model, the projection, the per-namespace sharing, and the
chart-less `Kustomization` path.

### 2. Export the Flux manifests

```bash
just mxc::export -d mxc/demo/cluster-flux
```

Files are written under `.mxc/flux/apps/<namespace>/<app>/`. One file per app is
the `HelmRelease` (or the `Kustomization` CR); the chart-less app also gets
`manifests/` with its payload and a kustomization that points at it.

### 3. Diff against the cluster

```bash
just mxc::flux::diff -d mxc/demo/cluster-flux
```

### 4. Apply directly (server-side apply)

```bash
just mxc::flux::apply -d mxc/demo/cluster-flux --now
```

### 5. Package one app as an OCI artifact

```bash
just mxc::flux::release podinfo v1.0.0 harbor.int.example.net/gitops -d mxc/demo/cluster-flux
```

---

## What the workloads show

| App | What it demonstrates |
|---|---|
| `infra/traefik` | a native upstream chart, coordinates under `flux.helmChart` |
| `infra/whoami` | chart coordinates and release policy in two blocks of the same engine |
| `infra/metallb-demo` | chart-less: `flux.kustomization` renders a Kustomization CR plus a payload |
| `home/podinfo` | the app-template values schema; `flux: {}` is enough to be deployed |
| `infra/worker` | model-only: no engine block, so no plane renders it (sizing tier example) |

---

## Two stages, and why

The root Kustomization holds the custom resources the workloads declare; the
CRDs that type them are installed by the separate `flux-system-crds` stage.
Flux server-side dry-runs a whole Kustomization before applying anything, so a
build carrying both a CR and its CRD fails with `no matches for kind` and
applies nothing. `prune: false` on that stage is part of the rule: pruning a CRD
deletes every custom resource of that kind.

This demo needs no third-party CRDs, so `crds/` is empty. The stage is here
because the *shape* is what a cluster has, and because an empty stage is cheaper
to keep than to retrofit.
