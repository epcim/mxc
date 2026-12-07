// vim: set ts=2 sw=2 et :
package catalog

import (
	"github.com/epcim/mxc/schema"
	"github.com/epcim/mxc/schema/mxc"
)

// #AppAdapter defines the fields mapped for the catalog.
//
// AD-028 Stage C (C3): this is the full-parameter projection. One dataset per
// app carries every domain MXC knows about — universal keys, container keys,
// and the engine blocks — so a renderer or an inspection tool never re-derives
// configuration per engine (AD-028 item 3). Secret bindings are references,
// never values.
#AppAdapter: S=schema.#BaseAppAdapter & {
	let _chart = (mxc.#EffectiveHelmChart & {app: S.spec}).chart
	let _ports = [if S.spec.ports != _|_ {S.spec.ports}, {}][0]
	let _expose = [if S.spec.expose != _|_ {S.spec.expose}, {}][0]
	let _storage = [if S.spec.storage != _|_ {S.spec.storage}, {}][0]
	let _secrets = [if S.spec.secrets != _|_ {S.spec.secrets}, {}][0]
	let _defaults = [if S.spec.defaults != _|_ {S.spec.defaults}, {}][0]

	output: {
		// Universal contract keys
		appName: S.spec.appName
		if S.spec.appDesc != _|_ {appDesc: S.spec.appDesc}
		if S.spec.appFqdn != _|_ {appFqdn: S.spec.appFqdn}
		if S.spec.flavor != _|_ {flavor: S.spec.flavor}
		if S.spec.tags != _|_ {tags: S.spec.tags}

		// Container keys (packaging)
		if S.spec.image != _|_ {image: S.spec.image}
		if len(_ports) > 0 {ports: _ports}
		if len(_expose) > 0 {expose: _expose}
		if len(_storage) > 0 {storage: _storage}

		// Payload and its schema pin
		if S.spec.valuesSchema != _|_ {valuesSchema: S.spec.valuesSchema}
		if S.spec.values != _|_ {values: S.spec.values}

		// Node defaults merged into this app
		if len(_defaults) > 0 {defaults: _defaults}

		// Secret bindings (references only, never values)
		if len(_secrets) > 0 {secrets: _secrets}

		// Chart coordinates, resolved through the shared precedence rule
		if len(_chart) > 0 {helmChart: _chart}
		if S.spec.kluctl != _|_ {kluctl: S.spec.kluctl}
		if S.spec.flux != _|_ {flux: S.spec.flux}
		if S.spec.k0rdent != _|_ {k0rdent: S.spec.k0rdent}
		if S.spec.kustomize != _|_ {kustomize_spec: S.spec.kustomize}
	}
}

// #Projection projects a ClusterConfig into flat parameters for Catalog.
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

	// Flat, queryable service catalog listing all workloads configured across the cluster
	services: [
		for catKey, catApps in P.cluster.apps
		for appKey, appSpec in catApps {
			name:     appSpec.appName
			category: catKey
			if appSpec.appDesc != _|_ {description: appSpec.appDesc}
			if appSpec.valuesSchema != _|_ {valuesSchema: appSpec.valuesSchema}
			image: [if appSpec.image != _|_ {appSpec.image}, null][0]

			let exposeVal = (appSpec & {expose: {}}).expose
			let defaultDomain = [if P.cluster.network.domain != _|_ {P.cluster.network.domain}, ""][0]
			let resolvedFqdn = [
				if appSpec.appFqdn != _|_ {appSpec.appFqdn},
				if exposeVal.http != _|_ && exposeVal.http.fqdn != _|_ {exposeVal.http.fqdn},
				if defaultDomain != "" {appSpec.appName + "." + defaultDomain},
				"",
			][0]

			// Auto-generate live URLs for any ingress-exposed ports or appFqdn
			endpoints: [
				if resolvedFqdn != "" {
					name: "http"
					url:  "https://" + resolvedFqdn
				},
				for portKey, exposeSpec in exposeVal
				if portKey != "http" && exposeSpec.target == "ingress" {
					name: portKey
					url: "https://" + [if exposeSpec.fqdn != _|_ {exposeSpec.fqdn}, appSpec.appName + "." + defaultDomain][0]
				},
			]
		}
	]

	// Simplified flat mapping of service names directly to their primary resolved FQDN
	endpoints: {
		for catKey, catApps in P.cluster.apps
		for appKey, appSpec in catApps {
			let exposeVal = (appSpec & {expose: {}}).expose
			let defaultDomain = [if P.cluster.network.domain != _|_ {P.cluster.network.domain}, ""][0]
			let resolvedFqdn = [
				if appSpec.appFqdn != _|_ {appSpec.appFqdn},
				if exposeVal.http != _|_ && exposeVal.http.fqdn != _|_ {exposeVal.http.fqdn},
				if defaultDomain != "" {appSpec.appName + "." + defaultDomain},
				"",
			][0]
			if resolvedFqdn != "" {
				// Keyed by <category>/<appKey>: the model identity. appName is not
				// unique (sys/traefik and zone-service/traefik both say "traefik")
				// and keying by it made the whole catalog plane unrenderable.
				"\(catKey)/\(appKey)": "https://" + resolvedFqdn
			}
		}
	}

	// Flat mapping of every application name directly to its compiled specification
	apps: {
		// Keyed by <category>/<appKey> for the same reason as `endpoints`:
		// appName is not a unique identity in this model.
		for catKey, catApps in P.cluster.apps
		for appKey, appSpec in catApps {
			"\(catKey)/\(appKey)": (#AppAdapter & {spec: appSpec, cluster: _facet}).output
		}
	}
}
