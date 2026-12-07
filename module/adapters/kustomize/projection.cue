// vim: set ts=2 sw=2 et :
package kustomize

import (
	"list"
	"github.com/epcim/mxc/schema"
)

// #AppAdapter handles parameter mapping and kustomization manifests for standalone Kustomize apps.
#AppAdapter: S=schema.#BaseAppAdapter & {
	output: {
		appName: S.spec.appName
		if S.spec.tags != _|_ {tags: S.spec.tags}

		// Direct kustomize specification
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

		// Overlays projection: extra raw Kubernetes resources (CRs, ConfigMaps, Secrets, IngressRoutes, etc.)
		if S.spec.kustomize != _|_ && S.spec.kustomize.overlays != _|_ {
			overlays: S.spec.kustomize.overlays
		}
		if S.spec.overlays != _|_ {
			customOverlays: S.spec.overlays
		}
		...
	}
}

// #Projection projects a ClusterConfig into flat parameters for Kustomize apps.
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

	// Every app is rendered. Applicability is adapter-owned (AD-041).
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
