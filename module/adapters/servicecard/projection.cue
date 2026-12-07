// vim: set ts=2 sw=2 et :
//
// # ServiceCard adapter (example)
//
// This package is a small, complete example of a custom MXC adapter. It shows
// that an adapter is only a CUE package with a known shape:
//
//   - `#AppAdapter` processes one `#AppIdentity` into one custom output.
//   - `#Projection` processes a whole cluster into a plane.
//   - `#Bind` is the lazy entry point that a cluster binds.
//
// The adapter lives in the MXC module (a reusable plane, not an app). A cluster imports it
// only when it wants this output. See `mxc-clusters/cluster-home/adapters.cue`
// for the lazy binding, and `docs/ARCH_DECISIONS.md` AD-029 for the model.
package servicecard

import (
	"github.com/epcim/mxc/schema"
	"github.com/epcim/mxc/schema/mxc"
)

// #AppAdapter renders one #AppIdentity into a provider-neutral ServiceCard.
//
// It declares the minimal adapter contract directly instead of unifying
// `schema.#BaseAppAdapter`. This keeps the example small and avoids copying the
// app's deployer selector, which can be a disjunction (`"kluctl" | "flux"`).
// A production adapter may unify `#BaseAppAdapter` when it needs the shared
// cluster/domain/ingress fields.
#AppAdapter: S={
	spec:    mxc.#App
	cluster: schema.#ClusterFacet
	domain?: string
	if (cluster & {network: domain: string}).network.domain != _|_ {
		domain: cluster.network.domain
	}

	output: {
		apiVersion: "mxc.example/v1"
		kind:       "ServiceCard"
		metadata: name: S.spec.appName
		spec: {
			if S.spec.appDesc != _|_ {description: S.spec.appDesc}
			tier: [if S.spec.flavor != _|_ {S.spec.flavor}, "default"][0]
			if S.spec.tags != _|_ {tags: S.spec.tags}

			if S.spec.image != _|_ {
				image: {
					repository: S.spec.image.repository
					tag:        S.spec.image.tag
				}
			}

			let _domain = [if S.domain != _|_ {S.domain}, "example.invalid"][0]
			let _expose = (S.spec & {expose: {}}).expose

			// One card endpoint per ingress-exposed port.
			endpoints: [
				for portName, portSpec in _expose
				if portSpec.target == "ingress" {
					name: portName
					url: "https://" + [
						if portSpec.fqdn != _|_ {portSpec.fqdn},
						"\(S.spec.appName).\(_domain)",
					][0]
				}
			]
		}
	}
}

// #Projection renders every app in a cluster. `appFilter` matches a bare app
// name ("homarr") or a "category/app" key ("home/homarr"), so the caller can
// export one card without evaluating the rest.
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

	appFilter?: string
	let _filter = (P & {appFilter: *"" | string}).appFilter

	apps: {
		for catKey, catApps in P.cluster.apps {
			for appKey, appSpec in catApps
			if _filter == "" || _filter == appKey || _filter == "\(catKey)/\(appKey)" {
				"\(catKey)/\(appKey)": (#AppAdapter & {
					spec:    appSpec
					cluster: _facet
				}).output
			}
		}
	}

	output: {"apps": apps}
}

// #Bind is the lazy cluster entry point. A cluster never imports this package
// for deployment. It binds the plane only when it wants the output, so the
// normal Flux or Kluctl path does not evaluate this adapter.
#Bind: {
	cluster:   mxc.#Cluster
	appFilter: *"" | string

	let _cluster = cluster
	let _filter = appFilter
	let _proj = #Projection & {
		cluster:   _cluster
		appFilter: _filter
	}

	adapters: servicecard: _proj
}
