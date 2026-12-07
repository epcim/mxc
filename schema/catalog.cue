// vim: set ts=2 sw=2 et :
package schemas

// The schema catalog (AD-021: every ref is pinned).
//
// One entry per upstream artifact. `schema::fetch` reads this file, downloads
// the pinned URL, and writes two artifacts:
//
//   fetched/<artifact>.<ref>.yaml|json   raw upstream file
//   generated/<artifact>.<ref>.*         converted output
//
// `ref` is required and must be a tag or a commit. `main`, `master`, and HEAD
// are rejected by `schema::validate`.
#Source: {
	type:     "crd" | "json-schema" | "openapi"
	name:     string
	repo:     string
	ref:      string
	path:     string
	artifact: string

	// Where a CUE type lands, when this artifact produces one. Omitted for a
	// fetched-only entry.
	//
	// `path` is relative to module/schema/external and carries the upstream
	// API version, so a major bump is a new package and a visible change at
	// every import site. The artifact version stays in the filename, so the
	// generating release is visible next to the API version.
	cue?: {
		package: string
		path:    string
	}
}

catalog: [...#Source] & [
	// kustomize openapi.json: DISABLED. No such artifact exists at
	// kyaml/v0.14.3, api/v0.19.0, or master on 2026-11-16 (404 on every
	// candidate path). Re-enable only with a confirmed source.
	// {
	// 	type:     "openapi"
	// 	name:     "kustomize"
	// 	repo:     "kubernetes-sigs/kustomize"
	// 	ref:      "<confirm>"
	// 	path:     "<confirm>"
	// 	artifact: "kustomize"
	// },
	{
		type:     "json-schema"
		name:     "app-template"
		repo:     "bjw-s-labs/helm-charts"
		ref:      "app-template-4.6.2"
		path:     "charts/library/common/values.schema.json"
		artifact: "app-template"
	},
	{
		// Flux HelmRelease CRD. It lives in helm-controller, not in flux2.
		// This is the input for AD-028 Stage C2 (schema conversion).
		type:     "crd"
		name:     "helmrelease"
		repo:     "fluxcd/helm-controller"
		ref:      "v1.7.1"
		path:     "config/crd/bases/helm.toolkit.fluxcd.io_helmreleases.yaml"
		artifact: "helmrelease"
		cue: {
			// The package name equals the last path element (CUE rule):
			// the API version. Imports alias it, e.g. fluxv2.
			package: "v2"
			path:    "flux/v2"
		}
	},
	{
		// Kustomize kustomization document. SchemaStore publishes no tags, so
		// the ref is the commit that last changed the file (2026-10-12).
		// Replaces the hand-written #Kustomization in module/schema/external.
		type:     "json-schema"
		name:     "kustomize"
		repo:     "SchemaStore/schemastore"
		ref:      "93276d3424c21f686441e0747c20907d084de04d"
		path:     "src/schemas/json/kustomization.json"
		artifact: "kustomization"
		cue: {
			package: "v1beta1"
			path:    "kustomize/v1beta1"
		}
	},
]
