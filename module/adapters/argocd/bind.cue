// vim: set ts=2 sw=2 et :
// STATUS (2026-12-08): NOT IMPLEMENTED — dormant until real demand (operator
// decision). This plane declares #Bind for discovery but ships no working
// output contract and no consumer; it is schema-only. Do not extend it. Wire a
// real Application projection only when demand exists — see
// docs/second-pass-prompt.md §4B, docs/engine-comparison.md, and
// docs/adapter-design-review.md (the chart-pin triplication finding).
package argocd

import "github.com/epcim/mxc/schema/mxc"

// #Bind is the lazy cluster entry point for the ArgoCD plane. A cluster never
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

	adapters: argocd: _proj
}
