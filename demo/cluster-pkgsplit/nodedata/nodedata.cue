// vim: set ts=2 sw=2 et :
//
// CLUSTER DATA package.
//
// The cluster-scoped half of the node: identity, network, and defaults. It
// imports the location package and nothing else cluster-local.
//
// The name `data` is deliberate: an app reads `_node.data.network.domain`, so
// the reader can tell node data from app data at the call site.
//
// It is typed by #Cluster, but it carries no apps. The composition root
// adds them. That split is what lets one category package compile alone.
package nodedata

import (
	"github.com/epcim/mxc/schema/mxc"
	_loc "github.com/epcim/gitops-infra/mxc/examples/cluster-pkgsplit/location"
)

data: mxc.#Cluster & {
	clusterName: "cluster-pkgsplit"
	environment: "development"

	network: {
		// Site facts come from the location package, not from this file.
		site:   _loc.data.site
		domain: _loc.data.domainSuffix
		dns: servers: _loc.data.dns.servers
		vips: {
			traefik: {
				address: "192.168.1.50"
				dns:     "traefik.\("homelab.lan")"
			}
			traefik_svc: {
				address: "192.168.1.51"
				dns:     "svc.\("homelab.lan")"
			}
		}
	}

	defaults: mxc.#DefaultsMxcLab & {
		env: TZ: _loc.data.timezone
		k8s: {
			distribution: "kwok"
			storage: defaultClass: "local-path"
			ingress: annotations: {
				"traefik.ingress.kubernetes.io/router.entrypoints": "websecure"
				"traefik.ingress.kubernetes.io/router.tls":         "true"
			}
		}
	}
}
