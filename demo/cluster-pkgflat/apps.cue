// vim: set ts=2 sw=2 et :
//
// FLAT BASELINE apps. Same three apps as the split layout, in one package and
// one file. Every app reads `cluster.*` directly; nothing is imported.
package mxc

import "github.com/epcim/mxc/schema/mxc"

cluster: apps: {
	cicd: {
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
				fqdn:   "ci.\(cluster.network.domain)"
			}
			kustomize: namespace: "cicd"
		}
	}

	home: {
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
				fqdn:   "homarr.\(cluster.network.domain)"
			}
			kustomize: namespace: "home"
		}
	}

	media: {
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
				fqdn:   "silo.\(cluster.network.domain)"
			}
			kustomize: namespace: "media"
			overlays: pvc: [{
				name:         "silo-data"
				size:         "4Gi"
				storageClass: cluster.defaults.k8s.storage.defaultClass
			}]
		}
	}
}
