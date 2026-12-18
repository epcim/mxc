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
			// Cluster-wide kustomize default (AD-030 merge chain, 2026-12-18).
			// Every app rendered by the Flux adapter receives this patch; a
			// store name that is split-horizon is pinned once here instead of in
			// each app instance. `patches` APPENDS, so an app's own patch does
			// not replace it — see check.cue.
			kustomize: patches: [{
				target: labelSelector: "demo.example/cluster-wide=true"
				patch: """
					- op: add
					  path: /spec/template/spec/hostAliases
					  value:
					    - ip: 172.31.22.10
					      hostnames:
					        - s3r.example.invalid
					"""
			}]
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
// committed `bind.cue` example. A real cluster directory commits neither this
// block nor an adapter import; `mxc::cue::render` writes the binding into a
// staged copy of the package and evaluates it there.
