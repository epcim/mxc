# Package-split cluster layout (PoC)

This demo tests one question: does a cluster directory become faster or
clearer when its data is split into independently named CUE packages instead
of one flat `package mxc`?

It is a side-by-side pair with [`cluster-pkgflat`](../cluster-pkgflat), which
carries the same node data and the same three apps in the flat layout.

## Layout

```text
cluster-pkgsplit/
├── location/location.cue      package location   site + level data, imports nothing
├── nodedata/nodedata.cue      package nodedata   cluster identity, network, defaults
├── apps/cicd/cicd.cue         package cicd       one category, imports nodedata
├── apps/home/home.cue         package home       one category, imports nodedata
├── apps/media/media.cue       package media      one category, imports nodedata
├── composition.cue            package mxc        the only file that sees every app
└── check.cue                  package mxc        vet gate, asserts the composed result
```

Dependency direction, and nothing may point backwards:

```text
location  <-  nodedata  <-  apps/<category>  <-  composition root
```

The location package is the reclass-style "class": one importable unit of site
data that several clusters can share. A cluster imports a location; a cluster
must not import another cluster. Two clusters that need shared data import the
same location package.

## What changes

- An app file can no longer read `cluster.*` through package scope. It reads
  `_node.data.*` and states the dependency in its import block.
- A category can be compiled alone: `cue export ./apps/cicd -e apps`.
- Cross-app work must live in the composition root, because a category package
  cannot see its siblings. The reloader-annotation loop in `composition.cue` is
  the example.

## What does not change

- The rendered Flux objects. `just mxc::test-pkgsplit` diffs the split export
  against the flat export and requires them to be identical.
- Full-cluster export cost. A full export must load every category either way.

## Measured (cue v0.17.0, 5 runs, min)

| Case | Split | Flat |
|---|---|---|
| Full Flux export, all apps | 2626 ms | 2723 ms |
| One category only (`./apps/cicd`) | 164 ms | not possible |
| Node data only (`./nodedata`) | 164 ms | not possible |
| `-e cluster` (whole composed node) | 2627 ms | 2943 ms |

The category-scoped number is the win. It loads the node data, the category
file, and that category's stack imports only.

## Required schema fix

The split layout did not compile at first. `schema.#BaseProjection` and
`schema.#BaseAppAdapter` read `cluster.network.domain` twice: once in the
conditional guard and once in the value. When the domain came from an imported
package (`location -> nodedata -> cluster`), CUE rejected it with:

```text
circular dependency in evaluation of conditionals:
(cluster & {network:{domain:string}}).network.domain changed after evaluation
```

The fix binds one vertex and uses it for both reads:

```cue
let _domain = (cluster & {network: {domain: string}}).network.domain
if _domain != _|_ {
	domain: _domain
}
```

## Run it

```bash
cue vet ./... -c            # compiles the split layout
cue export ./apps/cicd -e apps          # one category alone
cue export . -e adapters.flux.output.apps
```

`just mxc::test-pkgsplit` runs all of the above plus the flat comparison.
