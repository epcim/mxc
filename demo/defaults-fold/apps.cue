// vim: set ts=2 sw=2 et :
// Two apps: one with no `defaults` block (it takes the folded node defaults
// unchanged), one that extends them with its own overrides.
package mxc

import (
	"github.com/epcim/mxc/schema/mxc"
)

cluster: apps: demo: {
	// Takes the folded node defaults as-is.
	plain: mxc.#App & {
		appName: "plain"
		// AD-041: the plane is the block — an app with no `flux` block is on no
		// Flux plane and never renders. The empty block keeps the adapter
		// policy defaults; a real cluster states them once in its `#FluxBase`.
		flux: {}
		kustomize: namespace: "demo"
		image: {
			repository: "ghcr.io/stefanprodan/podinfo"
			tag:        "6.17.0"
		}
		ports: {}
	}

	// Extends the folded node defaults per key. The app value wins; a key the
	// app does not declare keeps the node value; maps merge key by key.
	extended: mxc.#App & {
		appName: "extended"
		flux: {}
		kustomize: namespace: "demo"
		image: {
			repository: "ghcr.io/stefanprodan/podinfo"
			tag:        "6.17.0"
		}
		ports: {}
		defaults: {
			env: {
				TZ: "Europe/Prague"
			}
			k8s: {
				storage: classes: {slow: "nvme"}
			}
		}
	}
}
