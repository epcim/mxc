# Defaults fold example (AD-031 R2)

This example proves the node defaults fold: ancestor `defaults` blocks are
merged into a cluster before any app is projected.

## The chain

| Level | File | Declares |
| --- | --- | --- |
| Root | `mxc.cue` `rootDefaults` | `env.TZ`, `env.GLOBAL_TIER`, `k8s.distribution`, `k8s.storage.defaultClass`, `k8s.storage.classes` |
| Site | `mxc.cue` `siteDefaults` | `env.GLOBAL_TIER`, `k8s.storage.classes.fast` |
| Cluster | `mxc.cue` `cluster.defaults` | `env.CLUSTER_SEAT`, `k8s.storage.defaultClass`, `k8s.ingress` |

The bind site (`bind.cue`) passes the chain root first:

```cue
adapters: (_flux.#Bind & {
	cluster:   _cluster
	inherited: [rootDefaults, siteDefaults]
}).adapters
```

`#Bind` folds `[rootDefaults, siteDefaults, cluster.defaults]` once and hands
the result to the projection as plain data. The cluster wins per key; the site
wins over the root; a key that only the root declares is kept.

## What to look at

```bash
cd mxc/demo/defaults-fold

cue export . -e adapters.flux.defaults --out yaml   # the folded node defaults
cue export . -e adapters.flux.output.apps --out yaml # the projected apps
```

Expected fold:

- `env.TZ` = `"UTC"` (root only)
- `env.GLOBAL_TIER` = `"site"` (site wins over root)
- `env.CLUSTER_SEAT` = `"prague"` (cluster only)
- `k8s.storage.defaultClass` = `"longhorn"` (cluster wins)
- `k8s.storage.classes.fast` = `"local-path"` (site wins)
- `k8s.storage.classes.backup` = `"s3"` (root only)

## Two ways to fold

**In CUE (`bind.cue`, this example)** — `#Bind` folds the chain during the
export. Simple, one command, but expensive: a comprehension-derived block
unified into a typed schema is re-walked for every consumer.

**Baked (`--chain`)** — `mxc::cue::render` folds the chain in a SEPARATE cue process and
injects the result as concrete data. Use this for real clusters:

```bash
just mxc::export -d mxc-clusters/<cluster> --adapters flux --chain '[rootDefaults, siteDefaults]'
```

The expression lists the ancestors, root first; the cluster's own `defaults`
is appended as the leaf. Measured on the same three-level example:

| Path | 2 apps | 9 apps |
| --- | --- | --- |
| In CUE (`bind.cue`) | 5.5 s | 34.8 s |
| Baked (`--chain`) | 0.41 s | 0.57–0.90 s |

Same output: the baked tree is identical to the in-CUE fold.

The fold is free when a cluster has no ancestor chain: `#Bind` detects a
single-element chain and skips the merge, and a standalone cluster keeps its
pre-R2 export cost (measured: no change on `cluster-flux` and `cluster-home`).

## Validation

```bash
just mxc::test::defaults-fold
```

The recipe vets this example, asserts the folded values, and asserts the
`#FoldDefaults` / `#TakeDefaults` fixtures in `mxc/test/defaults_merge.cue`.
