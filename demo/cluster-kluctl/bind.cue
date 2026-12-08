// vim: set ts=2 sw=2 et :
// Example lazy adapter binding for the kluctl plane.
//
// A real cluster directory does NOT commit this file. The binding is
// generated per export: the render stages a copy of the cluster package in a
// temp directory (each entry symlinked back to the cluster), writes this
// binding there as `zz_kluctl.<pid>.cue`, evaluates one expression and drops
// the stage. The staging is the point — an overlay that appears in the package
// another render is loading fails that render with
//   import failed: stat .../zz_kluctl.<pid>.cue: no such file or directory
//
// The `let` bindings avoid the `field: field` self-name collision between the
// `kluctl` label and the imported package name.
package mxc

import "github.com/epcim/mxc/adapters/kluctl"

let _kluctl = kluctl
let _cluster = cluster

adapters: (_kluctl.#Bind & {cluster: _cluster}).adapters
