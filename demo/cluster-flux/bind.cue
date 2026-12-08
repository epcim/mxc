// vim: set ts=2 sw=2 et :
// Adapter binding for the Flux plane, as a committed example.
//
// A real cluster directory does NOT commit this file. `mxc::cue::render` stages
// a copy of the package in a temp directory (every entry symlinked back to the
// cluster), writes a temporary `zz_flux.<pid>.cue` binding THERE, evaluates the
// requested expression, and removes the stage. The cluster package itself is
// never written to, so the six renders of `mxc::export --chunk --jobs 6` cannot
// see each other's overlay.
//
// This committed copy makes the binding shape visible and keeps it covered by
// the CUE validation suite. The `let` bindings avoid the `field: field`
// self-name collision between the `flux` label and the imported package name.
package mxc

import (
	"github.com/epcim/mxc/adapters/flux"
	"github.com/epcim/mxc/adapters/timoni"
)

let _flux = flux
let _timoni = timoni
let _cluster = cluster

adapters: (_flux.#Bind & {cluster: _cluster}).adapters
adapters: (_timoni.#Bind & {cluster: _cluster}).adapters

// Single-app selector variant (the render adds this when a selector is given):
//
//   adapters: (_flux.#Bind & {cluster: _cluster, appFilter: "podinfo"}).adapters
//
// `appFilter` accepts a bare app name or a `<category>/<appKey>` key and filters
// before the per-app projection.
