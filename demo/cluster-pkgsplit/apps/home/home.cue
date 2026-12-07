// vim: set ts=2 sw=2 et :
//
// ONE CATEGORY PACKAGE.
//
// `home` and `media` below are separate packages with the same shape as
// `cicd`. Their value is isolation: the CI gate for one category loads only
// that category and its stacks.
package home

import (
	"github.com/epcim/mxc/schema/mxc"
	_node "github.com/epcim/gitops-infra/mxc/examples/cluster-pkgsplit/nodedata"
)

apps: {
	homarr: mxc.#App & {
		appName:       "homarr"
		contextSchema: "#app-template"
		image: {
			repository: "ghcr.io/ajnart/homarr"
			tag:        "0.16.1"
		}
		ports: http: port: 7575
		expose: http: {
			target: "ingress"
			fqdn:   "homarr.\(_node.data.network.domain)"
		}
		kustomize: namespace: "home"
	}
}
