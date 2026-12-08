# Kluctl Plane Demo Cluster

kluctl is the **bootstrap plane** on a real cluster: it installs the CNI, the
operator CRDs and the Flux core, and from that point Flux owns steady state from
Git (AD-056, AD-057). This model is the smallest cluster that exercises what the
plane has to render, and `just mxc::test::kluctl-demo` asserts every claim below.

## Contents

| File | Holds |
|---|---|
| `mxc.cue` | the cluster domain contract: name, environment, lab defaults, network |
| `apps.cue` | three apps, one per shape the plane meets |
| `bind.cue` | the lazy `kluctl.#Bind` for this model (an example; a real cluster commits none) |
| `gotk-sync.yaml` | the two Flux stages the cluster reaches once kluctl is done |
| `cue.mod/pkg/github.com/epcim/mxc` | symlink to `module/`, so the model compiles without `vendir sync` |

## The three app shapes

| App | Declares | What it proves |
|---|---|---|
| `traefik` | `kluctl.helmChart` + `values` | a charted app reaches kluctl with complete coordinates and a concrete `skipPrePull: true` |
| `network-policies` | `kluctl: {}` + `kustomize.overlays` | a chart-less app leaves with **no** `helmChart` and **no** `helm-rendered.yaml`, only its overlay resources |
| `podinfo` | `kluctl:` **and** `flux:` | each plane exports its own copy of the same app — two owners of one release |

Each shape is a failure that already happened, not an option that might be
useful:

- `skipPrePull` is an optional schema field with a default, and a default never
  survives `cue export`. Without the concrete value kluctl reads `false`, looks
  for a project-local `.helm-charts/` directory that only `kluctl helm-pull`
  creates, and dies with *can't determine pulled chart dir. No base dir for
  charts found*.
- A chart-less app that still emits `helm-rendered.yaml` is a kustomization
  pointing at a file nobody writes; kluctl rejects the empty chart item first.
- Two engines on one app is the outage shape: both planes render, both apply,
  and helm-controller refuses with `conflict with "helm-controller"`. Declare the
  plane that owns the app, and keep the other block out.

## Export the kluctl project

From the repository root:

```bash
just mxc::export -d mxc/demo/cluster-kluctl --adapters kluctl
```

Plain form on purpose: `--chunk` and `--jobs` exist for a model too large for a
single evaluation, and this one is 3 apps. Expect:

```text
✓ Exported kluctl project for mxc/demo/cluster-kluctl (3 app include(s)) → mxc/demo/cluster-kluctl/.mxc/kluctl/
```

The generated project is the render candidate, not hand-written source:

| Path | Content |
|---|---|
| `vars.yml` | `adapters.kluctl.output`: one dict per kluctl app |
| `deployment.yml` | project root: loads the vars, then `- path: namespaces` before `- include: apps` |
| `apps/deployment.yml` | one include per kluctl app, each tagged `[<category>, <appKey>]` |
| `.kluctl.yml` | one target named after the cluster, with its discriminator |
| `namespaces/` | one Namespace per app namespace (kluctl does not create them) |
| `adapter/` | the chart template set (`helm-chart.yml`, `helm-values.yml`, `kustomization.yml`) |
| `adapter-chartless/` | the kustomize-only template set, for apps without a chart |

To deploy or diff that project against a cluster:

```bash
just mxc::kluctl::deploy -d mxc/demo/cluster-kluctl --dry-run
```

## The model itself

```bash
cue -C mxc/demo/cluster-kluctl vet ./... -c=false
```

The gate is the CUE type check: `bind.cue` binds `kluctl.#Bind` to this cluster,
so an app that declares a chart the schema cannot express fails here, before
anything renders.

## Two stages, and who owns what

kluctl bootstraps; Flux owns steady state. The boundary is observable, not a
decision: stage 2 ends when `flux-system` reports `Ready True` against a Git
revision.

| Stage | What runs it |
|---|---|
| 1. Infrastructure (machines, NICs, kubeconfig) | `infra/talos/clusters/<cluster>`, no Git |
| 2. Bring-up (CNI, CRDs, Flux core) | **kluctl**, from the generated project above |
| 3. Steady state (everything after) | **Flux**, from Git |

`gotk-sync.yaml` shows the shape Flux reaches in stage 3: a root Kustomization
plus a `flux-system-crds` stage it `dependsOn`, with `prune: false` on the CRD
stage — deleting a CRD deletes every custom resource of that kind. There is no
`flux-system-bootstrap` stage: the operator charts whose CRDs the root build
needs are kluctl-owned now, so there is no install half left for Flux to stage.

One engine per app, always. The demo's apps are kluctl-owned, so the Flux root
lists its own sync manifests and nothing else.
