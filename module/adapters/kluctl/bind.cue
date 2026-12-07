// vim: set ts=2 sw=2 et :
package kluctl

import (
	"list"
	"github.com/epcim/mxc/schema"
	"github.com/epcim/mxc/schema/mxc"
)

// #Bind is the lazy cluster entry point for the Kluctl plane (AD-029/AD-041).
// A cluster never imports this package. A generated overlay in the cluster
// package instantiates #Bind with the cluster value, so the projection only
// loads when the overlay exists (a committed binding is evaluated by
// every cue invocation — see the AD-029 notes on lazy adapters).
//
// appFilter is reserved: the kluctl plane exports a whole project
// (.mxc/kluctl/), so per-app selection is a no-op today. The field stays so
// the bind shape matches the other planes when per-app rendering returns.
//
// The `let` bindings avoid the `field: field` self-name collision documented
// in AD-026 (evaluator invariant S7).
#Bind: {
	cluster: mxc.#Cluster

	// Ancestor defaults, root -> leaf. A standalone cluster passes none.
	inherited?: [...mxc.#Defaults]

	appFilter: *"" | string

	let _cluster = cluster
	let _inherited = [if inherited != _|_ {inherited}, []][0]
	let _leaf = [if cluster.defaults != _|_ {cluster.defaults}, {}][0]
	let _chain = list.Concat([_inherited, [_leaf]])

	// A single-element chain has nothing to fold. The fast path keeps a
	// standalone cluster at its pre-R2 cost.
	let _folded = [
		if len(_chain) > 1 {(schema.#FoldDefaults & {
			"chain":       _chain
			"appendPaths": schema.#DefaultsListAppend
		}).out
		},
		_chain[0],
	][0]
	let _resolved = [if len(_chain) > 1 {_cluster & {"defaults": _folded}}, _cluster][0]
	let _proj = #Projection & {
		"cluster":   _resolved
		"appFilter": appFilter
	}

	adapters: kluctl: _proj
}
