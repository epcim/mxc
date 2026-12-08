// vim: set ts=2 sw=2 et :
package timoni

import "github.com/epcim/mxc/schema/mxc"

// #Bind is the lazy cluster entry point for the timoni plane (AD-029/AD-041).
// A cluster never imports this package. A generated overlay in the cluster
// package instantiates #Bind with the cluster value, so the projection only
// loads when the overlay exists (a committed binding is evaluated by
// every cue invocation — see the AD-029 notes on lazy adapters).
//
// The `let` bindings avoid the `field: field` self-name collision documented
// in AD-026 (evaluator invariant S7).
#Bind: {
	cluster: mxc.#Cluster

	// Per-app selection: the export recipe passes `category/appKey`; empty
	// renders the whole plane.
	appFilter: *"" | string

	let _cluster = cluster
	let _proj = #Projection & {
		"cluster":   _cluster
		"appFilter": appFilter
	}

	adapters: timoni: _proj
}
