// vim: set ts=2 sw=2 et :
package catalog_example

// A documented catalog entry. This file is an example: it is not part of
// `catalog.cue` and it is not compiled by the recipes.
//
// Copy the shape you need into ../catalog.cue and confirm the ref first:
//   https://raw.githubusercontent.com/<repo>/<ref>/<path>   -> 200
#Source: {
	// crd         Kubernetes CustomResourceDefinition. `fetch` extracts
	//             .spec.versions[0].schema.openAPIV3Schema and `convert`
	//             produces a CUE definition named #<Kind>Spec.
	// json-schema a plain JSON Schema document. `convert` emits its named
	//             definitions as a CUE package; a document without named
	//             definitions (a Helm chart values schema) is fetched only.
	// openapi     an OpenAPI document. Fetched and kept; no CUE conversion.
	type: "crd" | "json-schema" | "openapi"

	// Unique key. Used by `schema::fetch <name>` and reported by
	// `schema::status`. Two entries with the same name fail validation.
	name: string

	// Upstream repository, "owner/repo".
	repo: string

	// Pinned ref. A tag (v1.7.1, app-template-4.6.2) or a commit SHA.
	// main, master, and HEAD are rejected (AD-021).
	ref: string

	// Path inside the repository at that ref.
	path: string

	// Output stem. Files become:
	//   fetched/<artifact>.<ref>.yaml|json
	//   generated/<artifact>.<ref>.schema.json   (crd)
	//   generated/<artifact>.<ref>.defaults.yml  (crd)
	//   generated/<artifact>.<ref>.cue           (crd, via convert)
	// A '/' in the ref is flattened to '_' in the filename.
	artifact: string

	// Where a CUE type lands, when this artifact produces one. Omitted for a
	// fetched-only entry.
	cue?: {
		// CUE package name. Must equal the last element of `path`.
		package: string
		// Directory under module/schema/external. Carry the upstream API
		// version here, not the controller release: a major bump is then a
		// new package and a visible import change.
		path: string
	}
}

// Example 1: a CRD that becomes a CUE type.
exampleCRD: #Source & {
	type:     "crd"
	name:     "helmrelease"
	repo:     "fluxcd/helm-controller"
	ref:      "v1.7.1"
	path:     "config/crd/bases/helm.toolkit.fluxcd.io_helmreleases.yaml"
	artifact: "helmrelease"
	cue: {
		package: "v2"
		path:    "flux/v2"
	}
}

// Example 2: a chart values schema. Fetched only (no named definitions).
exampleValuesSchema: #Source & {
	type:     "json-schema"
	name:     "app-template"
	repo:     "bjw-s-labs/helm-charts"
	ref:      "app-template-4.6.2"
	path:     "charts/library/common/values.schema.json"
	artifact: "app-template"
}

// Example 3: an entry that must stay disabled. A wrong ref or a dead path is
// recorded with the evidence, never silently deleted: the next person needs to
// know the source was checked.
//
// exampleDisabled: #Source & {
// 	type:     "openapi"
// 	name:     "kustomize"
// 	repo:     "kubernetes-sigs/kustomize"
// 	ref:      "<confirm>"
// 	path:     "<confirm>"
// 	artifact: "kustomize"
// }
