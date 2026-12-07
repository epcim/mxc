// vim: set ts=2 sw=2 et :
package flux

import (
	"list"
	"github.com/epcim/mxc/schema"
	"github.com/epcim/mxc/schema/mxc"
)

// #Bind is the lazy cluster entry point for the Flux plane. A cluster never
// imports this package. A generated overlay in the cluster package instantiates
// #Bind with the cluster value, so `cue export -e 'adapters.flux.output.apps'`
// only loads the projection when the overlay exists.
//
// AD-031 R2: the bind site owns the node path. It receives the ancestor
// `defaults` blocks (root first) and folds them ONCE with the cluster's own
// block, then hands the resolved cluster to the projection.
//
// appFilter is the single-app selector. Empty means "all apps".
//
// The `let` bindings avoid the `field: field` self-name collision documented in
// AD-026 (evaluator invariant S7).
#Bind: {
	cluster: mxc.#Cluster

	// Ancestor defaults, root -> leaf. A standalone cluster passes none.
	inherited?: [...mxc.#Defaults]

	appFilter: *"" | string

	let _cluster = cluster
	let _filter = appFilter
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
		"appFilter": _filter
	}

	adapters: flux: _proj

	// Cross-domain values for other planes (Terraform, AD-032 sources).
	derived: {}
}
