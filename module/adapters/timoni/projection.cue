// vim: set ts=2 sw=2 et :
package timoni

import "github.com/epcim/mxc/schema"

// #Projection projects a cluster's timoni-bound apps into per-app bundle
// fragment files (AD-041 plane; timoni engine block per AD-028/042).
//
// Emission model (PoC A, 2026-12-08): one fragment file per app under
// `.mxc/timoni/apps/<name>.yaml` — the standard `files` contract. Fragments
// unify into one bundle when passed together (`timoni bundle vet -f
// .mxc/timoni/apps/*.yaml`): YAML is CUE-loadable, and per-app files keep
// the parallel export safe — one app writes exactly one file, no recipe-side
// aggregator, no enumeration cycle.
//
// The bundle head (apiVersion + name) is carried by exactly one fragment —
// the deterministic owner, the lexicographically first bound app — so
// fragment unification cannot conflict (the same discipline as the flux
// ns/repo owner rules).
#Projection: P=schema.#BaseProjection & {

	// Per-app selection: `category/appKey`, bare `appKey`, or empty (all).
	appFilter: *"" | string

	// Applicability is adapter-owned (AD-041): an app renders here when the
	// timoni engine block is present. Apps bound to other planes (kluctl,
	// flux charted/chartless) are not rendered — one app, one plane.
	let _apps = {
		for catKey, catApps in P.cluster.apps
		for appKey, appSpec in catApps
		if appFilter == "" || appFilter == appKey || appFilter == "\(catKey)/\(appKey)"
		if appSpec.timoni != _|_ {
			"\(catKey)/\(appKey)": appSpec
		}
	}

	apps: {
		for k, spec in _apps {
			// Presence reads with list-defaults (ADAPTER_PERFORMANCE_TODO
			// idiom 4) — no `//` fallbacks that force blocks.
			let _t = spec.timoni
			let _name = [if _t.name != _|_ {_t.name}, spec.appName][0]
			let _ns = [if _t.namespace != _|_ {_t.namespace}, spec.appName][0]

			// The bundle head is carried by the lexicographically first
			// bound app — deterministic, conflict-free unification.
			let _isHead = len([for k2, _a2 in _apps if k2 < k {k2}]) == 0

			// A timoni app without a module ref renders nothing (a vet
			// gate should catch this; v1 documents it).
			if _t.module != _|_ {
				let _instance = {
					module: url: _t.module
					if _t.version != _|_ {module: version: _t.version}
					namespace: _ns
					if _t.values != _|_ {values: _t.values}
				}

				let _fragment = {
					bundle: {
						if _isHead {
							apiVersion: "v1alpha1"
							name:       P.cluster.clusterName
						}
						instances: {"\(_name)": _instance}
					}
				}

				"\(_ns)/\(_name)": {
					appName: spec.appName
					namespace: _ns
					manifests: [_fragment]
					resourceFiles: []
					files: {".mxc/timoni/apps/\(_name).yaml": [_fragment]}
				}
			}
		}
	}

	output: {"apps": apps}
}
