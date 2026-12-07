// vim: set ts=2 sw=2 et :
//
// ONE CATEGORY PACKAGE.
//
// A category is its own package, so `cue export ./apps/cicd` compiles this
// file, the node data it imports, and the stacks it imports. It does not load
// the home or media apps.
//
// An app reads node data through the imported package. It can no longer read
// `cluster.*` (the composed value), so the dependency is visible at the top of
// the file instead of being implicit in package scope.
package cicd

import (
	"github.com/epcim/mxc/schema/mxc"
	_node "github.com/epcim/gitops-infra/mxc/examples/cluster-pkgsplit/nodedata"
)

apps: {
	woodpecker: mxc.#App & {
		appName:       "woodpecker"
		contextSchema: "#app-template"
		image: {
			repository: "woodpeckerci/woodpecker-server"
			tag:        "3.20.1"
		}
		ports: http: port: 8000
		expose: http: {
			target: "ingress"
			fqdn:   "ci.\(_node.data.network.domain)"
		}
		kustomize: namespace: "cicd"
	}
}
