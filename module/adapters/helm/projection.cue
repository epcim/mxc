// vim: set ts=2 sw=2 et :
package helm

import (
	"list"
	"github.com/epcim/mxc/schema"
	"github.com/epcim/mxc/schema/mxc"
)

// #AppAdapter handles parameter mapping for standalone Helm apps (with optional Kustomize post-processing).
#AppAdapter: S=schema.#BaseAppAdapter & {
	let _effectiveChart = (mxc.#EffectiveHelmChart & {app: S.spec}).chart

	output: {
		appName: S.spec.appName
		if S.spec.tags != _|_ {tags: S.spec.tags}

		if _effectiveChart.chartName != _|_ {
			helmChart: _effectiveChart
		}

		if S.spec.values != _|_ {
			values: S.spec.values
		}

		// Optional kustomize configuration for post-helm custom resources/overlays
		if S.spec.kustomize != _|_ {
			kustomize: {
				for k, v in S.spec.kustomize if k != "resources" && k != "overlays" {
					"\(k)": v
				}

				let defaultResources = [
					if S.spec.kustomize.resources != _|_ {S.spec.kustomize.resources},
					[],
				][0]

				resources: list.Concat([
					defaultResources,
					[
						if S.spec.kustomize.overlays != _|_ {"overlays/mxc-overlays.yaml"},
					],
				])
			}
		}

		if S.spec.kustomize != _|_ && S.spec.kustomize.overlays != _|_ {
			overlays: S.spec.kustomize.overlays
		}
		if S.spec.overlays != _|_ {
			customOverlays: S.spec.overlays
		}
		...
	}
}

// #Projection projects a ClusterConfig into flat parameters for Helm apps.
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

	// Every app is rendered. Applicability is adapter-owned (AD-041): an app
	// declares payload, never an engine.
	apps: {
		for catKey, catApps in P.cluster.apps {
			for appKey, appSpec in catApps {
				"\(appSpec.appName)": (#AppAdapter & {
					"spec":    appSpec
					"cluster": _facet
				}).output
			}
		}
	}

	output: {
		"apps": apps
	}
}
