# ServiceCard adapter

This is an example custom adapter for MXC. It shows the three-part adapter
shape:

| Part | Purpose |
| --- | --- |
| `#AppAdapter` | Process one `#App` into one custom output. |
| `#Projection` | Process a whole cluster into a plane of outputs. |
| `#Bind` | Lazy entry point. A cluster binds the plane only when it needs it. |

The adapter is a normal CUE package. It lives in the MXC module as a reusable
plane, not in an app package, and it imports only `github.com/epcim/mxc/schema`.

## Use from a cluster

```cue
import "github.com/epcim/mxc/adapters/servicecard"

let _cluster = cluster
let _sc = servicecard

adapters: (_sc.#Bind & {cluster: _cluster}).adapters
```

Export the plane:

```bash
cue export . -e 'adapters.servicecard.output.apps' --out yaml
cue export . -e 'adapters.servicecard.output.apps."home/homarr"' --out yaml
```

## App-local renderer

An app can also ship a renderer in its own package. See `#HomarrCard` in
`mxc.app/homarr/homarr.cue`. The app package is a
self-contained CUE unit; a renderer that understands the app domains can live
there and load only on demand.

```cue
import _homarr "github.com/epcim/gitops-infra/mxc-clusters/cluster-home/mxc.app/homarr"

adapters: homarrCard: (_homarr.#HomarrCard & {
	spec: cluster.apps.home.homarr
}).output
```

See AD-029 in `docs/ARCH_DECISIONS.md`.
