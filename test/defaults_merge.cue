// vim: set ts=2 sw=2 et :
package test

import (
	schema "github.com/epcim/mxc/schema"
)

// AD-031 R2 fixtures: the defaults fold and the app take-and-extend.
//
// Every value here is concrete data. The rule under test is "concrete only":
// the fold never receives a schema-shaped block, and no result is re-typed.

// ---------------------------------------------------------------------------
// Fold: root -> site -> cluster, nearest wins, per key, two levels.
// ---------------------------------------------------------------------------
foldChain: [
	// root
	{
		env: {TIER: "enterprise", ZONE: "global", TZ: "UTC"}
		k8s: {
			distribution: "k8s"
			storage: {defaultClass: "standard", classes: {fast: "ssd"}}
		}
	},
	// site
	{
		env: {ZONE: "prague"}
		k8s: storage: {classes: {fast: "local-path"}}
	},
	// cluster
	{
		env:   {TIER: "lab"}
		k8s:   storage: defaultClass: "longhorn"
		extra: one: "value"
	},
]

foldResolved: (schema.#FoldDefaults & {chain: foldChain}).out

// ---------------------------------------------------------------------------
// Take: the app's own defaults over the folded node defaults.
// ---------------------------------------------------------------------------
takeNode: {
	env: {TIER: "lab", ZONE: "prague"}
	k8s: {
		distribution: "k8s"
		storage: {defaultClass: "longhorn", classes: {fast: "local-path", slow: "hdd"}}
		runtime: tolerations: [{key: "node", operator: "Exists"}]
		ingress: annotations: {"a": "node"}
	}
}

// The app overrides one scalar, deletes one key, appends to an additive list,
// and adds one nested map entry.
takeApp: {
	env:    {TIER: "prod"}
	remove: k8s: ["distribution"]
	k8s: {
		distribution: "k3s"
		storage: {classes: {slow: "nvme"}}
		runtime: tolerations: [{key: "app", operator: "Exists"}]
		ingress: annotations: {"b": "app"}
	}
}

takeResolved: (schema.#TakeDefaults & {
	node:        takeNode
	app:         takeApp
	appendPaths: schema.#DefaultsListAppend
}).out
