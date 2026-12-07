// vim: set ts=2 sw=2 et :
//
// COMPOSITION ROOT.
//
// This is the only file that sees every app. Cross-app policies and adapter
// bindings must live here (or in an adapter), because a category package
// cannot see its siblings. That is the price of the split, and it is also the
// reason the split stays honest: no app file can silently depend on another
// app file.
//
// The root imports node data and the category packages, then assembles
// `cluster`. Nothing imports this package. The graph is:
//
//     location <- nodedata <- apps/<category> <- composition root
package mxc

import (
	"github.com/epcim/mxc/schema/mxc"
	_flux "github.com/epcim/mxc/adapters/flux"

	_node "github.com/epcim/gitops-infra/mxc/examples/cluster-pkgsplit/nodedata"
	_cicd "github.com/epcim/gitops-infra/mxc/examples/cluster-pkgsplit/apps/cicd"
	_home "github.com/epcim/gitops-infra/mxc/examples/cluster-pkgsplit/apps/home"
	_media "github.com/epcim/gitops-infra/mxc/examples/cluster-pkgsplit/apps/media"
)

cluster: mxc.#Cluster & _node.data & {
	apps: {
		cicd:  _cicd.apps
		home:  _home.apps
		media: _media.apps
	}
}

// Cross-app policy: the reloader annotation for every non-infra category.
// This comprehension is the reason a flat package used to be convenient. It
// stays in the root, where the full inventory is in scope.
for category, categoryApps in cluster.apps if category != "infra" {
	for appName, appSpec in categoryApps {
		cluster: apps: "\(category)": "\(appName)": values: podAnnotations: "reloader.stakater.com/auto": "true"
	}
}

// Flux plane binding, same shape a real cluster uses.
let _fluxPkg = _flux
let _cluster = cluster

adapters: (_fluxPkg.#Bind & {cluster: _cluster}).adapters
