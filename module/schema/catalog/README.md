# Reserved: schema catalog output mount point

This directory is reserved for the schema catalog tool's CUE output.

Today the generated types live in `../external/` (`#HelmReleaseSpec` from the
pinned Flux CRD) and are copied there by `just schema::sync` from
`../../../schema/generated/`.

The catalog tool is self-contained at the repository root:

```
mxc/schema/          the tool: catalog.cue, justfile, scripts, fetched, generated
mxc/module/schema/   the CUE package: validation types and generated types
```

This folder stays empty until the tool is mounted across repositories (a
vendir source or a git submodule). Do not add a `.cue` file here without wiring
an import: CUE would treat it as a new package under the module.
