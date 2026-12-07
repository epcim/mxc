# MXC schema catalog

Pinned upstream schemas for MXC, plus the logic that turns them into CUE types.

This directory is self-contained. It owns the catalog, the fetch, and the
conversion. It is the only place that talks to an upstream repository.

```
catalog.cue          config: which upstream, which pinned ref, which artifact
docs/                a documented example catalog entry (not compiled)
.agents/skills/      agent skill: when and how to use this tool
fetched/             raw upstream files, committed
generated/           converted artifacts (JSON schema, defaults, CUE), committed
justfile             the command surface, including the conversion step
```

## Usage

From the repository root (the `schema` module is wired in the root `justfile`):

```bash
just schema::list          # print the catalog, no network
just schema::validate      # enforce the catalog rules
just schema::status        # which pinned artifacts exist locally
just schema::fetch         # fetch every pinned artifact
just schema::fetch helmrelease
just schema::convert       # JSON Schema -> CUE definition
just schema::sync          # copy generated CUE types into the module package
just schema::sync --check  # fail when the module copy is stale (CI gate)
just schema::clean --force # remove fetched/ and generated/
```

The refresh path is always the same three steps:

```bash
just schema::fetch && just schema::convert && just schema::sync
```

## Where the output goes

Converted CUE is copied into `../module/schema/external/`. That is the only
write outside this directory, and it is required: the CUE compiler can only
import a type that lives inside the module package.

| Source type | Output | Package |
| --- | --- | --- |
| any entry with a `cue` block | `../module/schema/external/<cue.path>/<artifact>.<ref>.cue` | `<cue.package>` |
| any entry without a `cue` block | fetched only | none |

`cue.path` carries the upstream **API version**, so a major bump is a new
package and a visible change at every import site. The package name equals the
last path element (a CUE rule), so it is the API version too:

```
entry cue.path            import                                          definition
flux/v2                   github.com/epcim/mxc/schema/external/flux/v2    #HelmReleaseSpec
kustomize/v1beta1         github.com/epcim/mxc/schema/external/kustomize/v1beta1  #Kustomization
```

The generating release stays in the filename (`helmrelease.v1.7.1.cue`), next
to the API version, so both are visible.

`../module/schema/catalog/` is reserved for a future cross-repository mount of
this tool's output. It is empty today.

## Rules (AD-021)

1. `ref` is **required**. `main`, `master`, and `HEAD` are rejected by
   `schema::validate`. Use a tag, or a commit SHA when the upstream has no tag
   for the artifact.
2. A failed fetch is **fatal**. No `continue`, no partial success.
3. The pinned ref is part of every filename: `helmrelease.v1.7.1.yaml`.
4. A bump is coexist -> migrate -> delete: add the new artifact, move the
   consumers, then delete the old artifact in a separate commit.
5. `required` is stripped from a CRD spec fragment only. MXC composes fragments
   (AD-030): the app block, the cluster defaults, and the adapter default each
   supply part of the final object. A fragment-level `required` would force
   every author to repeat the field. A complete JSON Schema document keeps its
   `required` markers: it is authored, not composed.

## Adding an artifact

1. Add an entry to `catalog.cue`. Confirm the ref exists before you commit:
   `https://raw.githubusercontent.com/<repo>/<ref>/<path>` must return 200.
2. `just schema::validate`
3. `just schema::fetch <name>` and inspect `fetched/`.
4. `just schema::convert <name>` for a CRD (JSON Schema and OpenAPI entries are
   data for a consumer, not a CUE type).
5. `just schema::sync` and commit both repositories' files.

## Offline use

`list`, `validate`, and `status` do not use the network. `fetch` does. In a
restricted sandbox, run the fetch on a machine with access; the artifacts then
travel with the commit.

## For agents

`.agents/skills/schema-catalog/SKILL.md` is the operational skill: commands,
the catalog contract, conversion rules, the replace-a-hand-type recipe, and the
traps that cost time (package-name rule, `just` flag consumption, fish scoping).

## Related

- AD-021 (pinned refs, refresh procedure)
- AD-028 Stage C2 (CRD -> CUE type conversion) and Stage D (this tool)
- AD-035 (structural defaults in the adapters)
## Name uniqueness for `--out jsonschema`

The `jsonschema` exporter keeps one global name table across packages. Two
definitions with the same short name collide when both land in one exported
closure. Rules that follow:

- Every definition converted from a `json-schema` document carries an
  `Upstream` suffix (`#KustomizationUpstream`). `Spec` is not safe:
  hand-written names already occupy `#HelmChartSpec` and `#ImageSpec`.
- Provider-internal definitions carry the provider prefix
  (`#InfisicalField`, `#VaultField`).
- Do not re-export a definition under the same name across packages
  (`#SecretContract` is declared once, in `schema/secrets/contract.cue`).
