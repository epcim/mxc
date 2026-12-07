# Flat cluster layout (baseline)

This demo is the comparison baseline for
[`cluster-pkgsplit`](../cluster-pkgsplit). It is not a recommended pattern.

It carries the same node data and the same three apps, in one flat
`package mxc`:

```text
cluster-pkgflat/
├── mxc.cue      node data, cross-app policy, Flux binding
├── apps.cue     all three categories, reading `cluster.*` directly
└── check.cue    vet gate, same assertions as the split layout
```

Use it to compare readability and compile time. `just mxc::test-pkgsplit`
requires the two layouts to render identical Flux objects.
