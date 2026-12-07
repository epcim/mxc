// vim: set ts=2 sw=2 et :
package mxc

import (
	"github.com/epcim/mxc/schema/mxc"
)

// AD-031 R2 example: ancestor defaults folded into a cluster, then extended by
// each app.
//
// The chain models a real location tree:
//
//	root topology defaults
//	  -> site defaults
//	    -> cluster defaults  (this file)
//
// The bind site (`bind.cue`) owns the path and passes the ancestors in order.
// Nothing here is schema shaped: every block holds concrete data only.

// Root: the values that apply to every cluster in the topology.
rootDefaults: {
	env: {
		GLOBAL_TIER: "enterprise"
		TZ:          "UTC"
	}
	k8s: {
		distribution: "k8s"
		storage: {
			defaultClass: "standard"
			classes: {fast: "ssd", backup: "s3"}
		}
	}
}

// Site: one region. It overrides one root value and adds one key.
siteDefaults: {
	env: {GLOBAL_TIER: "site"}
	k8s: storage: classes: {fast: "local-path"}
}

cluster: mxc.#Cluster & {
	clusterName: "defaults-fold-demo"
	environment: "development"

	defaults: {
		env: {CLUSTER_SEAT: "prague"}
		k8s: {
			storage: defaultClass: "longhorn"
			ingress: {
				class: "traefik"
				annotations: {
					"traefik.ingress.kubernetes.io/router.entrypoints": "websecure"
				}
			}
		}
	}

	network: {
		domain: "defaults-fold.lan"
		vips: {}
	}
}
