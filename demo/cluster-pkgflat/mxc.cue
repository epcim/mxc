// vim: set ts=2 sw=2 et :
//
// FLAT BASELINE. Not a recommended pattern. It exists only to compare layout
// and compile time against `cluster-pkgsplit`, which carries the same three
// apps and the same node data. Keep the two in step when either changes.
//
// Node data and adapters live here; the three apps live in apps.cue. All files
// share `package mxc`, so any file can read `cluster.*` with no import.
package mxc

import (
	"github.com/epcim/mxc/schema/mxc"
	_flux "github.com/epcim/mxc/adapters/flux"
)

cluster: mxc.#Cluster & {
	clusterName: "cluster-pkgflat"
	environment: "development"

	network: {
		site:   "prague"
		domain: "homelab.lan"
		dns: servers: ["192.168.1.1"]
		vips: {
			traefik: {
				address: "192.168.1.50"
				dns:     "traefik.homelab.lan"
			}
			traefik_svc: {
				address: "192.168.1.51"
				dns:     "svc.homelab.lan"
			}
		}
	}

	defaults: mxc.#DefaultsMxcLab & {
		env: TZ: "Europe/Prague"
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

// Cross-app policy: same comprehension as the split layout. Here it sits next
// to the apps, and the file boundary does not hide anything.
for category, categoryApps in cluster.apps if category != "infra" {
	for appName, appSpec in categoryApps {
		cluster: apps: "\(category)": "\(appName)": values: podAnnotations: "reloader.stakater.com/auto": "true"
	}
}

let _fluxPkg = _flux
let _cluster = cluster

adapters: (_fluxPkg.#Bind & {cluster: _cluster}).adapters
