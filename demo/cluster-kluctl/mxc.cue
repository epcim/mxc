// vim: set ts=2 sw=2 et :
package mxc

import (
	"github.com/epcim/mxc/schema/mxc"
)

cluster: mxc.#Cluster & {
	clusterName: "cluster-kluctl-demo"
	environment: "development"
	defaults: mxc.#DefaultsMxcLab & {
		env: {
			TZ: "Europe/Prague"
		}
		k8s: {
			distribution: "k3s"
			storage: defaultClass: "local-path"
			ingress: class:        "traefik"
		}
	}
	network: {
		domain: "kluctl-demo.lan"
		vips: {}
	}
}

// `cluster` above is the domain contract only. The adapter binding is lazy and
// this demo commits it as `bind.cue` so the mechanism stays visible; a real
// cluster directory commits neither the binding nor an adapter import.
