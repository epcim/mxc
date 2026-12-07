# Flux 2.x GitOps Deployment Example with MXC

This example demonstrates native **Flux 2.x GitOps** deployment using the **Model-X Configuration (MXC)** framework.

---

## 🎯 Architecture

* **CUE upstream:** Declarative topology and workload model (`mxc.cue`, `apps.cue`).
* **Flux adapter (`adapters/flux`):** Compiles high-level `#App` definitions into native Flux CRDs:
  * `source.toolkit.fluxcd.io/v1` (`HelmRepository`)
  * `helm.toolkit.fluxcd.io/v2` (`HelmRelease`) when the app has `flux.helmChart`
  * `kustomize.toolkit.fluxcd.io/v1` (`Kustomization`) when the app has no chart
* **Unified Helm execution:** Both native Helm charts (`traefik`) and container workloads (`podinfo` via `bjw-s/app-template`) are compiled into standard `HelmRelease` resources.
* **In-Cluster SOPS Decryption:** Flux `kustomize-controller` decrypts SOPS-encrypted secrets using the `sops-age-key` in `flux-system`.

---

## 📁 File Structure

```text
cluster-flux/
├── cue.mod/            # CUE module definitions and dependencies
├── vendir.yml          # Vendir sync to local or remote MXC module
├── mxc.cue             # Root cluster topology and adapter bindings
├── apps.cue            # Workloads configured with adapter: "flux"
├── gotk-sync.yaml      # Flux GitRepository and root Kustomization
├── kustomization.yaml  # Kustomize entrypoint
└── README.md           # This guide
```

---

## 🚀 Workflows

### 1. Validate Configuration
```bash
cue -C mxc/demo/cluster-flux vet -c=false ./...
```

### 2. Export Rendered Flux Manifests
```bash
just mxc::export -d mxc/demo/cluster-flux
```
The adapter declares the files. They are written under
`mxc/demo/cluster-flux/.mxc/flux/apps/<ns>/<app>/`; the Flux `Kustomization`
`spec.path` points at the same place.

### 3. Server-Side Diff
```bash
just mxc::flux-diff -d mxc/demo/cluster-flux
```

### 4. Direct Apply (SSA Push)
```bash
just mxc::flux-apply -d mxc/demo/cluster-flux --now
```

### 5. Package as OCI Release Artifact
```bash
just mxc::flux-release podinfo v1.0.0 -d mxc/demo/cluster-flux harbor.int.apealive.net/gitops
```
