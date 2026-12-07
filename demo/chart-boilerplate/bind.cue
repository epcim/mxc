// vim: set ts=2 sw=2 et :
package mxc

// The lazy adapter binding, as a committed example. A real cluster directory
// lets `just mxc::_render` generate this file per invocation.
import "github.com/epcim/mxc/adapters/flux"

let _flux = flux
let _cluster = cluster

adapters: (_flux.#Bind & {cluster: _cluster}).adapters
