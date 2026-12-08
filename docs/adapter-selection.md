# Adapter selection and the export contract

Status: IMPLEMENTED (2026-11-19). Supersedes the earlier proposal note.
Decisions: AD-041 (unified export) and AD-042 (cluster type + facet +
engine-owned chart keys).

## Selecting a plane

The engine is a CLI decision. `#App` has no `adapter` key.

```bash
just mxc::export -d mxc-clusters/cluster-home                 # default: flux
just mxc::export <app> --adapters flux -d mxc-clusters/cluster-home
just mxc::export --adapters catalog,servicecard -d mxc-clusters/cluster-home
MXC_ADAPTERS=flux just mxc::export -d mxc-clusters/cluster-home
```

Precedence: `--adapters` flag (comma list or repeated) > `MXC_ADAPTERS` >
default `flux`.

Discovery: a plane is a directory under `mxc/module/adapters/` that declares
`#Bind:`. Today that is `argocd, catalog, flux, helm, kustomize, servicecard,
timoni`. A directory without `#Bind` is not selectable. A package outside the module is
selected with `--pkg <import-path>`; it must expose the same `#Bind` shape.

Unknown names fail closed and print the discovered planes.

Plane status (2026-12-08):

- `flux` — the enabled in-cluster deployer (GitOps pull).
- `timoni` — the push-based CLI plane (PoC A, 2026-12-08): one bundle
  fragment per bound app under `.mxc/timoni/apps/<name>.yaml`; fragments
  unify into one bundle (`timoni bundle vet -f .mxc/timoni/apps/*.yaml`).
  Coordinates are engine-owned: the `timoni?` block on `#AppIdentity`
  (`name, module, version, values, namespace`). The bundle head
  (`apiVersion` + `name`) is carried by the lexicographically first bound
  app so fragments never conflict.
- `argocd` — **NOT IMPLEMENTED**, dormant until real demand (2026-12-08);
  `#Bind` stays for discovery only. Do not extend.
- `kluctl` — the bootstrap plane; deferred as a general app plane.

## Rendering and storing

A plane is exportable when it exposes `adapters.<plane>.output.apps`.

```cue
output: apps: "<ns>/<app>": {
	appName:       string
	namespace:     string
	manifests:     [...]      // documents for renderers and tests
	resourceFiles: [...]      // source-file references
	files: {                  // written by MXC, verbatim
		"<path relative to the cluster root>": [...documents]
	}
}
```

Rules:

1. The **adapter** owns the store and the controller read path. Flux writes
   `.mxc/flux/apps/<ns>/<app>/...` and puts the same payload path in its
   `Kustomization.spec.path`.
2. `apps` is one output type, not the contract for everything. It is a
   projected instance (usually a Kubernetes app). Other output types may
   follow (for example terraform vars) with their own fields.
3. MXC writes `files`; it knows no plane layout. Do not add a per-plane
   fish/yq writer.
4. Paths are relative to the cluster root, so single-app and full export agree.
5. A path collision is a defect, not a merge.

## Applicability

Applicability is adapter-owned; there is no per-app selector key.

- Flux renders an app when Flux owns its payload:
  - chart present under `flux.helmChart` (or an app-template values schema)
    -> `HelmRelease`;
  - no chart -> Flux `Kustomization` with a `manifests/` payload layer.
- An app whose only chart is `kluctl.helmChart` is a kluctl app. Flux does not
  emit it (`render: false`), so it cannot produce a Kustomization that points
  at kluctl artifacts that do not exist.
- When a second deployer is enabled, two planes claiming one app must fail
  loudly. The guard exists and is dormant today.

## Chart keys are engine-owned

No neutral `#App.helmChart`.

| Plane | Coordinates | Policy |
| --- | --- | --- |
| Flux | `flux.helmChart` | `flux.helmRelease`, `flux.kustomization` |
| Kluctl | `kluctl.helmChart` | `kluctl.*` |

Flux never reads `kluctl.*`. Config keys are camelCase; PascalCase stays for
Kubernetes Kind names inside manifest documents.

## Cluster context

`#BaseAppAdapter.cluster` is `#ClusterFacet`, not the whole `#Cluster`. Each
projection derives one facet (`clusterName`, `environment`, `domain?`,
`network? {domain}`, `defaults?`, `env?`) and passes it to every app. The app
inventory stays with `#BaseProjection.cluster`, so a per-app adapter does not
re-unify 30 apps.

`#Cluster` is the only cluster type; `network?` and `apps?` are optional fields.
