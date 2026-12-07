// vim: set ts=2 sw=2 et :
package schema

import (
	"github.com/epcim/mxc/schema/mxc"
)

// #ClusterFacet is the part of a cluster an app adapter may read (AD-042).
//
// A per-app adapter never needs the app inventory: it projects ONE app. Passing
// `#Cluster` made every app re-unify the whole cluster value, so a single-app
// export cost grew with the total app count. The facet holds cluster-level
// context only; the inventory stays with `#BaseProjection.cluster`.
#ClusterFacet: {
	clusterName: string
	environment: string
	domain?:     string
	network?: {
		domain: string
		...
	}
	defaults?: mxc.#Defaults
	env?: [string]: string
	...
}

// BaseProjection defines the global, cluster-wide projection properties.
#BaseProjection: {
	cluster: mxc.#Cluster

	// TODO: Deprecate individual flat mapping of cluster-level globals below,
	// and instead have downstream templates/renderers directly consume the `cluster` object itself.
	clusterName: cluster.clusterName
	environment: cluster.environment
	domain?:     string
	// One vertex feeds both the guard and the value. Reading
	// `cluster.network.domain` twice made the conditional re-evaluate when the
	// domain came from an imported package (location -> cluster data).
	let _domain = (cluster & {network: {domain: string}}).network.domain
	if _domain != _|_ {
		domain: _domain
	}

	// Merge node defaults directly at the defaults level
	defaults?: mxc.#Defaults
	if cluster.defaults != _|_ {
		defaults: cluster.defaults
	}

	// Flat properties for downstream rendering engines
	if defaults != _|_ {
		if defaults.k8s.ingress.class != _|_ {
			ingressClass: defaults.k8s.ingress.class
		}
		if defaults.env != _|_ {
			env: defaults.env
		}
	}
	if cluster.env != _|_ {
		env: cluster.env
	}

	apps?: [string]:     _
	overlays?: [string]: _
	...
}

// BaseAppAdapter defines the standard 1:1 adapter interface for a single workload.
#BaseAppAdapter: {
	spec:    mxc.#App
	cluster: #ClusterFacet
	// Simple projections inherit appName. Deployment-aware adapters set name
	// from the DeployAlpha key; instanceName remains an override point.
	name:         *spec.appName | string
	instanceName: *name | string
	appInstance:  *instanceName | string

	// TODO: Deprecate individual flat mapping of cluster-level globals below,
	// and instead have adapters directly consume the `cluster` object itself.
	clusterName: cluster.clusterName
	environment: cluster.environment
	domain?:     string
	// One vertex feeds both the guard and the value. Reading
	// `cluster.network.domain` twice made the conditional re-evaluate when the
	// domain came from an imported package (location -> cluster data).
	let _domain = (cluster & {network: {domain: string}}).network.domain
	if _domain != _|_ {
		domain: _domain
	}

	// Merge node defaults directly at the defaults level
	defaults?: mxc.#Defaults
	if cluster.defaults != _|_ {
		defaults: cluster.defaults
	}
	if spec.defaults != _|_ {
		defaults: spec.defaults
	}

	if defaults != _|_ {
		if defaults.k8s.ingress.class != _|_ {
			ingressClass: defaults.k8s.ingress.class
		}
		if defaults.k8s.ingress.annotations != _|_ {
			annotations: defaults.k8s.ingress.annotations
		}
	}

	output: {
		appName: spec.appName
		// NOTE: Each adapter define what metadata is relevant for its own
		// Direct metadata delivery
		// if spec.tags != _|_ { tags: spec.tags }
		// if spec.k0rdent != _|_ { k0rdent: spec.k0rdent }
		// if spec.secrets != _|_ { secrets: spec.secrets }
		// if spec.values != _|_ { values: spec.values }
		// if spec.kustomize != _|_ { kustomize_spec: spec.kustomize }

		...
	}
}
