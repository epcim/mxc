// vim: set ts=2 sw=2 et :
package flux

// Structural defaults for the Flux adapter (AD-035).
//
// The rule: a defaults structure is loaded first and unified, so the adapter
// never pipes a value per key. Every field below is a CUE default
// (`*value | type`): an absent field keeps the default, a caller value unifies
// over it, and `...` keeps the struct open because the real type
// (`#HelmChartSpec`, `#HelmReleaseSpec`) does the validation.
//
// Why CUE and not a YAML file: YAML holds concrete data only. Unifying two
// concrete values is a conflict, not an override. The `*` default marker is the
// mechanism that removes the per-key fallback, and CUE is the only place that
// marker exists. This also matches the repo rule that embedded documents are
// authored as native CUE first.

// #ChartDefaults is the chart binding: coordinates plus the values payload.
// It is a data carrier, not a validation type.
#ChartDefaults: {
	repo:         *"" | string
	chartName:    *"" | string
	chartVersion: *"" | string
	releaseName:  *"" | string
	namespace:    *"" | string
	values: *{} | {...}
	...
}

// #KustomizeDefaults covers the three kustomize inputs the adapter reads.
// `overlays` uses null to mean "not declared", so the caller can tell an
// absent overlay list from an empty one.
#KustomizeDefaults: {
	namespace: *"" | string
	patches: *[] | [...]
	images: *[] | [...]
	overlays: *null | [...]
	...
}

// #HelmReleaseDefaults is the adapter's engine default. It is CONCRETE on
// purpose: it is the last element of the AD-030 merge chain, and #MergeDomain
// requires concrete data (a schema-shaped input re-walks every optional field
// once per app). The cluster and the app override it through the same merge.
#HelmReleaseDefaults: {
	interval: "15m"
	install: {createNamespace: true}
}
