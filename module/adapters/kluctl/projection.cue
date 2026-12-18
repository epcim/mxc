// vim: set ts=2 sw=2 et :
package kluctl

import (
	"list"
	"github.com/epcim/mxc/schema"
)

// #AppAdapter handles the 1:1 parameter delivery for a single application.
// All complex validation resides inside the schema layer (validation.cue / apps.cue).
//
// Performance contract (AD-027 rule 7, verified 2026-11-23): optional fields
// are read through their DEFAULT EMPTY SHAPE `(spec & {key: {}}).key`, never
// through a `{key: _}` wildcard and never through a function that unifies the
// spec with a wildcard (`fn.#Pick`). On an app that declares `kluctl.helmChart`
// the wildcard form made the evaluator explore the whole value space: the
// kluctl export OOM'd (rc=137) while other engine adapters, using
// empty shapes, rendered the SAME app in 1.3 s. `_isAppTemplate` is deprecated: there is one
// generic helm path, values live in the CUE spec (`values:`), and the adapter
// stays simple.
#AppAdapter: S=schema.#BaseAppAdapter & {
	let _specOverlays = (S.spec & {overlays: {}}).overlays
	let _hasPVC = (S.spec.storage != _|_) || (_specOverlays.pvc != _|_)

	output: {
		// Direct metadata delivery. Optional fields are read with a direct
		// conditional (`S.spec.key != _|_`): the empty-shape pre-unification
		// `(spec & {key: {}}).key` fails here because the fixtures half of
		// #AppAdapter declares `spec: _` (untyped), which makes the closed
		// spec read through a wildcard — "cannot reference optional field".
		// Direct reads are cheap and provably correct on the closed #App.
		// This plane carries only kluctl-owned metadata; other engines' keys
		// are never projected.
		if S.spec.tags != _|_ {
			tags: S.spec.tags
		}
		if S.spec.secrets != _|_ {
			secrets: S.spec.secrets
		}
		if S.spec.values != _|_ {
			values: S.spec.values
		}
		if _specOverlays != _|_ {
			overlays: _specOverlays
		}

		if (S.spec & {kustomize: {}}).kustomize != _|_ {
			kustomize_spec: S.spec.kustomize
		}

		// Pass-through or generate kustomize file-lists
		if (S.spec & {kustomize: {}}).kustomize != _|_ {
			kustomize: {
				for k, v in S.spec.kustomize if k != "resources" && k != "overlays" {
					"\(k)": v
				}

				// Chartless apps (no kluctl.helmChart) get no phantom
				// helm-rendered.yaml: their kustomization lists only the
				// overlay resources below (for example overlays/pvc.yaml).
				//
				// A GIT-sourced chart has no chartName, but kluctl still renders
				// it into helm-rendered.yaml and REFUSES to proceed unless the
				// kustomization lists that file:
				//   "kustomization.yaml does not include the rendered helm chart:
				//    helm-rendered.yaml"  (measured 2026-12-18 on cognis)
				// So chartName OR git.url is the chart witness — the same pair the
				// plane recipe uses to pick the helm adapter.
				let _kluctlBlock = [if S.spec.kluctl != _|_ {S.spec.kluctl}, {}][0]
				let _chart = [if _kluctlBlock.helmChart != _|_ {_kluctlBlock.helmChart}, {}][0]
				let _git = [if _chart.git != _|_ {_chart.git}, {}][0]
				let _hasChart = _chart.chartName != _|_ || _git.url != _|_
				let defaultResources = [
					if S.spec.kustomize.resources != _|_ {S.spec.kustomize.resources},
					[if _hasChart {"helm-rendered.yaml"}],
				][0]

				resources: list.Concat([
					defaultResources,
					[
						if S.spec.kustomize.overlays != _|_ {"overlays/mxc-overlays.yaml"},
					],
					[
						if _hasPVC && !list.Contains(defaultResources, "overlays/pvc.yaml") {"overlays/pvc.yaml"},
					],
				])
			}
		}

		if (S.spec & {kustomize: {}}).kustomize != _|_ && S.spec.kustomize.overlays != _|_ {
			kustomize_overlays: S.spec.kustomize.overlays
		}
		...
	}
}

// #Projection projects a ClusterConfig into flat parameters for Kluctl.
#Projection: P=schema.#BaseProjection & {
	// AD-042: pass only the cluster-level context an app adapter reads, never
	// the whole app inventory.
	let _facet = {
		clusterName: P.cluster.clusterName
		environment: P.cluster.environment
		if P.cluster.domain != _|_ {domain: P.cluster.domain}
		if P.cluster.network != _|_ {network: {domain: P.cluster.network.domain}}
		if P.cluster.defaults != _|_ {defaults: P.cluster.defaults}
		if P.cluster.env != _|_ {env: P.cluster.env}
	}

	// appFilter is an optional selector for single-app exports. It filters
	// before the adapter runs, so a single-app render never pays for the
	// other apps.
	appFilter?: string
	let _filter = (P & {appFilter: *"" | string}).appFilter

	// Map workloads using our simplified, declarative #AppAdapter.
	// Applicability (AD-041): only apps that declare the `kluctl` engine block
	// are projected. Apps of other engines never enter this plane.
	apps: {
		for catKey, catApps in P.cluster.apps {
			for appKey, appSpec in catApps
			if appSpec.kluctl != _|_
			if _filter == "" || _filter == appKey || _filter == "\(catKey)/\(appKey)" {
				"\(appKey)": (#AppAdapter & {
					"spec":    appSpec
					"cluster": _facet
				}).output
			}
		}
	}

	// Streamlined overlays (global cluster policies only)
	overlays: {
		if P.cluster.defaults != _|_ && P.cluster.defaults.k8s != _|_ && P.cluster.defaults.k8s.networkPolicies != _|_ {
			networkPolicies: [for v in P.cluster.defaults.k8s.networkPolicies {v}]
		}
	}

	// Filtered output parameters for the Kluctl engine. Explicit, not a
	// comprehension over P: `for k, v in P` forces evaluation of EVERY field
	// of the projection (including each #AppAdapter output against the full
	// app spec) just to copy it, which is the O(N²) memory blow behind the
	// rc=137 exports. State the keys the templates consume.
	// The lets avoid the AD-026 self-name collision (`apps: apps` inside the
	// output struct would reference the field being defined).
	let _apps = apps
	let _overlays = overlays
	output: {
		if _apps != _|_ {
			apps: _apps
		}
		if _overlays != _|_ {
			overlays: _overlays
		}
	}
}
