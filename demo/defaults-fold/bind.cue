// vim: set ts=2 sw=2 et :
package mxc

import "github.com/epcim/mxc/adapters/flux"

let _flux = flux
let _cluster = cluster

// The bind site. It owns the node path: `inherited` is root first, and the
// cluster's own `defaults` is the leaf. `#Bind` folds the chain once and hands
// the result to the projection as plain data.
//
// The folded value is readable at `adapters.flux.defaults`. Each app adapter
// receives it as `nodeDefaults` and extends it with the app's own block.
adapters: (_flux.#Bind & {
	cluster:   _cluster
	inherited: [rootDefaults, siteDefaults]
}).adapters
