// vim: set ts=2 sw=2 et :
//
// ONE CATEGORY PACKAGE.
//
// The storage class is read from node defaults, not hardcoded and not read
// from the composed cluster. Same value, explicit dependency.
package media

import (
	"github.com/epcim/mxc/schema/mxc"
	_node "github.com/epcim/gitops-infra/mxc/examples/cluster-pkgsplit/nodedata"
)

apps: {
	silo: mxc.#App & {
		appName:       "silo"
		contextSchema: "#app-template"
		image: {
			repository: "ghcr.io/silo-server/silo-server"
			tag:        "latest"
		}
		ports: http: port: 8080
		expose: http: {
			target: "ingress"
			fqdn:   "silo.\(_node.data.network.domain)"
		}
		kustomize: namespace: "media"
		overlays: pvc: [{
			name:         "silo-data"
			size:         "4Gi"
			storageClass: _node.data.defaults.k8s.storage.defaultClass
		}]
	}
}
