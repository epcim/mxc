package probe

import "github.com/epcim/mxc/schema/external"

ok: external.#Kustomization & {
	labels: [{pairs: {app: "x"}}]
	patches: [{
		target: {kind: "Deployment", name: "y"}
		patch: "..."
	}]
}
