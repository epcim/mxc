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

	// Where a CUE type lands, when this artifact produces one. Two homes,
	// decided by WHO consumes the type:
	//
	//  - module/schema/external: types the MXC ADAPTERS import (kustomize,
	//    flux). Path is relative to module/schema/ and carries the upstream
	//    API version, so a major bump is a new package and a visible change at
	//    every import site.
	//  - `local.path`: types ONE APP PACKAGE imports. Path is GIT_ROOT
	//    relative and ends inside that package's schema/ subdir — the schema
	//    travels with the app package (AD-040: a package is the publish
	//    unit), so the package is independent of the mxc module's tree.
	cue?: {
		package: string
		path:    string
	}
	local?: {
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
	// ----- CloudNativePG (AD-060) -------------------------------------------
	// One operator release, three artifacts: the chart's values schema (the
	// operator app) and the two CRDs whose documents the model renders
	// (Cluster, Database). Tag prefixes differ per upstream repo — the chart
	// lives in cloudnative-pg/charts and is tagged `cloudnative-pg-v<chart>`,
	// the operator in cloudnative-pg/cloudnative-pg tagged `v<operator>`.
	// Both pinned to the versions mxc.app/apealive/cnpg deploys.
	{
		type:     "json-schema"
		name:     "cnpg-values"
		repo:     "cloudnative-pg/charts"
		// Values schema stays at 0.27.0: the 0.30.0 schema converts to union-typed
		// fields that crash the Flux adapter (list.Concat nil deref, CUE 0.17).
		// The CHART pin lives in the app package (0.30.0); this schema is a typo
		// gate for the keys we set, which are identical in both releases.
		ref:      "cloudnative-pg-v0.27.0"
		path:     "charts/cloudnative-pg/values.schema.json"
		artifact: "cnpg-values"
		// Package-local (AD-040): only the cnpg app package imports its
		// chart values type; the schema travels with the package.
		local: {
			package: "cloudnative_pg"
			path:    "mxc-clusters/home/mxc.app/apealive/cnpg/schema/helm/cloudnative_pg"
		}
	},
	{
		type:     "crd"
		name:     "cnpg-cluster"
		repo:     "cloudnative-pg/cloudnative-pg"
		ref:      "v1.31.0"
		path:     "config/crd/bases/postgresql.cnpg.io_clusters.yaml"
		artifact: "cnpg-cluster"
		local: {
			package: "v1"
			path:    "mxc-clusters/home/mxc.app/apealive/cnpg/schema/postgresql.cnpg.io/v1"
		}
	},
	{
		type:     "crd"
		name:     "cnpg-database"
		repo:     "cloudnative-pg/cloudnative-pg"
		ref:      "v1.31.0"
		path:     "config/crd/bases/postgresql.cnpg.io_databases.yaml"
		artifact: "cnpg-database"
		local: {
			package: "v1"
			path:    "mxc-clusters/home/mxc.app/apealive/cnpg/schema/postgresql.cnpg.io/v1"
		}
	},
]
