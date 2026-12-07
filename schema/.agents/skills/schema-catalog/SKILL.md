---
name: mxc-schema-catalog
description: Use when fetching, pinning, converting, or refreshing upstream schemas consumed by MXC (CRDs, JSON Schemas, OpenAPI), or when a hand-written CUE type in module/schema/external should be replaced by a generated one. Covers the mxc/schema tool: catalog.cue, schema::fetch|convert|sync|status|validate|clean, the versioned output packages, and the pinning rules.
---

# MXC schema catalog

Tool directory: `mxc/schema/`. Output: CUE packages under
`mxc/module/schema/external/`.

`mxc/module/schema` is a CUE package; the tool is not. Never put the catalog
back inside the module.

## Commands

Run from anywhere inside the repository:

```bash
just schema::list                 # catalog, no network
just schema::validate             # unique names, pinned refs, known types
just schema::status               # which artifacts exist locally
just schema::fetch [name...]      # download pinned refs; fatal on failure
just schema::convert [name...]    # JSON Schema -> CUE (crds and json-schema)
just schema::sync [--check]       # copy into module/schema; --check is the CI gate
just schema::clean --force        # remove fetched/ and generated/
```

Refresh is always: `fetch` -> `convert` -> `sync`.

## Layout

```
mxc/schema/
├── catalog.cue     config: one entry per upstream artifact
├── justfile        recipes; the conversion is inlined
├── fetched/        raw upstream files, COMMITTED
├── generated/      converted artifacts, COMMITTED
├── docs/           catalog.example.cue, field-by-field documentation
├── .agents/        this skill
└── README.md       usage and rules
```

`fetched/` and `generated/` are committed on purpose: they are the reviewable
pinned artifact, and `convert` must run offline.

## Catalog entry

```cue
{
	type:     "crd" | "json-schema" | "openapi"
	name:     "helmrelease"                  // unique key for fetch/convert
	repo:     "fluxcd/helm-controller"       // owner/repo
	ref:      "v1.7.1"                       // REQUIRED, pinned; main/master/HEAD rejected
	path:     "config/crd/bases/..."         // path inside the repo at that ref
	artifact: "helmrelease"                  // output stem
	cue: {                                    // omit => fetched only
		package: "v2"                        // must equal the last path element
		path:    "flux/v2"                   // dir under module/schema/external
	}
}
```

`cue.path` carries the upstream **API version**. `cue.package` equals its last
element because CUE requires it; imports alias the product name:

```cue
import fluxv2 "github.com/epcim/mxc/schema/external/flux/v2"

HelmRelease?: fluxv2.#HelmReleaseSpec
```

The **generating release** stays in the filename: `helmrelease.v1.7.1.cue`.
Both axes are visible at the use site.

## Conversion rules

| Type | Output | `required` |
| --- | --- | --- |
| `crd` | one definition `#<Kind>Spec` from `.spec` | stripped (MXC composes fragments, AD-030) |
| `json-schema` with named definitions | the document's own definitions, each suffixed `Upstream` | kept (authored document) |
| `json-schema` without named definitions | fetched only, no file | n/a |
| `openapi` | fetched only | n/a |

A fetch failure, an empty body, or an unknown ref is **fatal**. No `continue`.

## Add or bump an artifact

1. Confirm the URL returns 200:
   `https://raw.githubusercontent.com/<repo>/<ref>/<path>`
   For a repository with no tags, pin the commit SHA that last changed the
   file, and say so in a comment.
2. Add the entry to `catalog.cue`; run `just schema::validate`.
3. `just schema::fetch <name>`, inspect `fetched/`.
4. `just schema::convert <name>`; inspect `generated/<artifact>.<ref>.cue`.
5. `just schema::sync`; run the module gates.
6. Bump is coexist -> migrate -> delete: add the new artifact, move the
   consumers, delete the old file in a separate commit.

## Replace a hand-written type

Keep the extension, drop the duplication:

```cue
// module/schema/external/kustomize.cue
import kz "github.com/epcim/mxc/schema/external/kustomize/v1beta1"

#Kustomization: close({
	kz.#Kustomization       // generated upstream document
	overlays?: [...]        // the only MXC addition
})
```

Never edit a generated file. If a field is missing, fix the catalog ref.

## Traps found the hard way

- **Package name must equal the last path element.** `package flux` inside
  `flux/v2` is rejected. Name the package after the API version and alias it
  at the import.
- **Two definitions with the same name in one package unify silently.** That is
  why a generated type never shares a directory with a hand-written one.
- **`just` consumes `--flag` arguments** before the recipe sees them. A recipe
  that needs a flag declares `*args` and reads `{{args}}`.
- **`version` is a reserved variable in fish.** Use `crd_version`.
- **`set -l` inside an `if` block is block-local in fish.** Declare the variable
  before the branch when it is used after it.
- **`cue import jsonschema` needs `$schema`** or it treats the input as data.
- **`--out jsonschema` has ONE name table across packages.** Two definitions
  with the same short name collide when both land in one exported closure,
  even from different packages. That is why generated defs get the `Upstream`
  suffix (`#KustomizationUpstream`) — `Spec` is NOT safe, hand-written names
  already occupy `#HelmChartSpec` and `#ImageSpec` — and why provider-internal
  defs carry the provider prefix (`#InfisicalField`, `#VaultField`).
  The CRD path injects it; the whole-document path already has it.

## Gates

```bash
just schema::validate
just schema::sync --check
cd mxc/module && cue vet -c=false ./schema/... ./adapters/...
just mxc::test-app-contract
just mxc::test-flux-chart
```

`sync --check` is the only gate that proves the module copy matches the
catalog. It does **not** detect a newer upstream release: bumping a pin is
manual and deliberate (AD-021).
