// vim: set ts=2 sw=2 et :
package argocd

import (
	"github.com/epcim/mxc/schema"
	"github.com/epcim/mxc/schema/mxc"
)

// #AppAdapter defines the specific fields mapped for ArgoCD values overrides.
#AppAdapter: S=schema.#BaseAppAdapter & {
	output: {
		// Direct metadata delivery: these are the fields used by ArgoCD values overrides
		if S.spec.secrets != _|_ {secrets: S.spec.secrets}
		if S.spec.values != _|_ {values: S.spec.values}
	}
}

// #Projection projects a ClusterConfig into flat parameters for ArgoCD.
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

	// --- Static ArgoCD-Helm Adapter Projection (As in Proposal) ---

	// Every app is rendered. Applicability is adapter-owned (AD-041).
	// KNOWN GAP (2026-11-23): unlike the flux adapter, there is no kluctl
	// exclusion gate here — a kluctl-declared app would be projected to
	// argocd too. No argocd consumer exists yet (schema-only plane); add
	// the same `kluctl`-block gate as adapters/flux/projection.cue before
	// wiring this plane to a cluster.

	// 1. argocd/services.yaml flat list input for ApplicationSets
	services: [
		for catKey, catApps in P.cluster.apps
		for appKey, appSpec in catApps {
			let _chart = (mxc.#EffectiveHelmChart & {app: appSpec}).chart
			svc: appSpec.appName
			chart: [if _chart.chartName != _|_ {_chart.chartName}, "app-template"][0]
			chartVersion: [if _chart.chartVersion != _|_ {_chart.chartVersion}, "4.6.2"][0]
		}
	]

	// 2. operational overrides mapped to <svc>/values-override.yaml
	overrides: {
		for catKey, catApps in P.cluster.apps
		for appKey, appSpec in catApps {
			"\(appSpec.appName)": (#AppAdapter & {spec: appSpec, cluster: _facet}).output
		}
	}

	// 3. Consolidated output block for export tasks
	output: {
		if len(services) > 0 {
			"services": services
		}
		if len(overrides) > 0 {
			"overrides": overrides
		}
	}
}
