# Chart boilerplate and shared endpoints

This example shows two things a cluster directory needs when it hosts many
chart workloads:

1. **One boilerplate per cluster** for the Helm settings that repeat — release
   interval, drift detection, namespace wiring, the chart-agnostic values key.
2. **One endpoint table** for the URLs that more than one app reads.

Both live **in the cluster directory**. MXC core stays chart-agnostic.

---

## Files

```text
demo/chart-boilerplate/
├── local/boilerplate.cue   #ChartBoilerplate — this cluster's repeated settings
├── mxc.cue                 cluster + the endpoint table
├── apps.cue                two apps: a native chart and app-template
├── bind.cue                the Flux adapter binding
├── check.cue               start-here assertions (CUE, not shell)
└── vendir.yml              vendors ../../module into cue.mod/pkg
```

## The mixin

```cue
// apps.cue
traefik: _local.#ChartBoilerplate & {
	appName: "traefik"
	kustomize: namespace: "kube-system"   // stated once
	flux: helmChart: {repo: ..., chartName: "traefik", chartVersion: "34.2.0"}
	values: deployment: replicas: 2
}
```

`flux.helmChart.namespace` derives from `kustomize.namespace`, so the release
and the rendered kustomization cannot disagree.

An app wins per key. The boilerplate says `flux.HelmRelease.interval: "15m"`;
`portal` says `"5m"`, and the release carries `5m`.

`check.cue` proves both: the boilerplate value reaches a native chart, and the
app override wins on app-template.

### Why `#ChartBoilerplate` is open at every level

A definition is closed by default. A closed mixin rejects the app's own fields
(`chartName`, `image`, `ports`) as `field not allowed`, because the mixin, not
the app contract, would define the field set. The mixin therefore ends each
level with `...`. The authoritative closed type stays `#App`.

> **Measured gap:** `#App` ends with `...` today, so an unknown key at the app
> root (`imag:` instead of `image:`) still passes `cue vet`, with or without
> this mixin. Closing `#App` is an AD-034 rule 1 decision and a separate change.

## The endpoint table

```cue
// mxc.cue
endpoints: {
	auth:   "https://auth.\(cluster.network.domain)"
	portal: "portal.\(cluster.network.domain)"
	otel:   "http://otel-collector.observability.svc.cluster.local:4317"
}
```

`portal` reads the same field for its env value and for its ingress host:

```cue
expose: http: {target: "ingress", fqdn: endpoints.portal}
values: controllers: main: containers: main: env: {
	AUTH_URL: endpoints.auth
	OTEL_URL: endpoints.otel
}
```

One change to the domain moves every consumer, including the values payload.

Inside one package a plain field is enough. Across packages the reading app
imports the defining package — that is what `mxc-library` stacks do when they
read `#Mimir.kustomize.namespace`. Neither case needs a new MXC key.

## app-template gets the same boilerplate

`portal` declares no chart. Its coordinates come from the app-template default
chart, and the boilerplate still supplies the release policy, the namespace,
and the shared values key. Container intent (`image`, `ports`, `expose`) stays
on the app, because that is the app-template values shape.

## Run it

```bash
just mxc::test-chart-boilerplate
```

The recipe vendors the module when `cue.mod/pkg` is missing, then runs
`cue vet -c=false ./...`. `check.cue` binds every expectation to the rendered
`HelmRelease` spec, so a wrong or missing value fails the vet.

## Not decided here

- **No global values merge in the adapter.** Chart value shapes differ, so a
  cluster-wide values merge would only move conflicts, not remove them.
- **The boilerplate is not in `mxc-library`.** The library holds generic stack
  definitions; the recurring values are this installation's choices.
- **Promoting a stack default into the boilerplate is manual.** When a value
  turns out to be cluster-wide, move it from the app into `local/` and delete
  it from the app.
