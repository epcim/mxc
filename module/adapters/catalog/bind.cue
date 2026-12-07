// vim: set ts=2 sw=2 et :
package catalog

import "github.com/epcim/mxc/schema/mxc"

// #Bind is the lazy cluster entry point for the Catalog plane. A cluster never
// imports this package. A generated overlay in the cluster package instantiates
// #Bind with the cluster value, so the domain package stays adapter-free.
//
// The `let` bindings avoid the `field: field` self-name collision documented in
// AD-026 (evaluator invariant S7).
#Bind: {
	cluster: mxc.#Cluster

	let _cluster = cluster
	let _proj = #Projection & {
		cluster: _cluster
	}

	adapters: catalog: _proj
}
