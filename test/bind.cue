package test

import (
	"github.com/epcim/mxc/adapters/catalog"
	"github.com/epcim/mxc/adapters/flux"
	"github.com/epcim/mxc/schema/mxc"
)

// #Bind fixture: the lazy cluster entry point used by `just mxc::_render`.
// A cluster package never imports an adapter; the recipe writes a temporary
// overlay that instantiates exactly this shape. These values prove that the
// binding compiles and that the selector filters before the per-app projection.
bindCluster: mxc.#Cluster & {
	clusterName: "bind-fixture"
	environment: "test"
	network: {
		domain: "bind.test"
		vips: {}
	}
	defaults: {
		env: {CLUSTER_VAR: "cluster"}
		k8s: storage: {defaultClass: "cluster-class"}
	}
	apps: demo: {
		podinfo: mxc.#App & {
			appName: "podinfo"
			image: {
				repository: "ghcr.io/stefanprodan/podinfo"
				tag:        "6.7.1"
			}
			ports:  {}
			expose: {}
		}
	}
}

// Lazy bindings: the same shape the generated overlay produces.
bindFlux: flux.#Bind & {
	cluster: bindCluster
}

// Ancestor defaults, root first. The cluster's own block is the leaf and
// wins; the root fills the keys the cluster does not declare.
bindInherited: flux.#Bind & {
	cluster: bindCluster
	inherited: [{
		env: {ROOT_VAR: "root", CLUSTER_VAR: "must-not-win"}
		k8s: storage: {defaultClass: "root-class", classes: {fast: "root-fast"}}
	}]
}

// Single-app selector variant.
bindFluxFiltered: flux.#Bind & {
	cluster:   bindCluster
	appFilter: "podinfo"
}

bindCatalog: catalog.#Bind & {
	cluster: bindCluster
}
