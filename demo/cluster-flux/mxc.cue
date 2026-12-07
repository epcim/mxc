// vim: set ts=2 sw=2 et :
package mxc

import (
	"github.com/epcim/mxc/schema/mxc"
)

cluster: mxc.#Cluster & {
	clusterName: "cluster-flux-demo"
	environment: "development"
	defaults: mxc.#DefaultsMxcLab & {
		env: {
			TZ: "Europe/Prague"
		}
		k8s: {
			distribution: "k3s"
			storage: defaultClass: "local-path"
			ingress: {
				class: "traefik"
				annotations: {
					"traefik.ingress.kubernetes.io/router.entrypoints": "websecure"
					"traefik.ingress.kubernetes.io/router.tls":         "true"
				}
			}
			secrets: {
				provider: "secrets"
			}
		}
	}
	network: {
		domain: "flux-demo.lan"
		vips: {
			traefik: {address: "192.168.1.100", dns: "traefik.flux-demo.lan"}
		}
	}
}

// `cluster` above is the domain contract. Adapter bindings are lazy: see the
// committed `bind.cue` example. Real cluster directories commit neither this
// block nor an adapter import; `just mxc::_render` generates a temporary
// `zz_<plane>.<pid>.cue` overlay and removes it after the export.
