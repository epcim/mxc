// vim: set ts=2 sw=2 et :
package test

import (
	"github.com/epcim/mxc/schema/mxc"
	catalog "github.com/epcim/mxc/adapters/catalog"
	flux "github.com/epcim/mxc/adapters/flux"
)

// AD-028 Stage C fixture: the full-parameter projection (C3).
//
// Two apps cover the two mutually exclusive packaging modes (AD-034 rule 2 in
// spirit): a chart app, which takes its container settings from chart values,
// and a container app, which declares image/ports/expose itself. The catalog
// projection must carry every domain of both, resolved.
contractCluster: mxc.#Cluster & {
	clusterName: "contract-fixture"
	environment: "test"
	network: {
		domain: "contract.test"
		vips: {}
	}
	defaults: {
		env: {TIER: "test"}
		k8s: storage: {defaultClass: "local-path"}
		// Cluster-wide Flux policy. The app's engine block wins per key; an
		// absent key keeps this value (AD-030 merge order).
		flux: helmRelease: {
			timeout:         "5m"
			targetNamespace: "demo"
		}
	}
	apps: demo: {
		chartapp: mxc.#App & {
			appName: "chartapp"
			flux: helmChart: {
				repo:         "https://example.test/charts"
				chartName:    "demo"
				chartVersion: "1.2.3"
				releaseName:  "chartapp"
				namespace:    "demo"
			}
			values: {replicas: 2}
			// AD-028 Stage C: the engine block must reach the rendered
			// HelmRelease, not stay typed and unused.
			flux: helmRelease: {
				interval: "30m"
				upgrade: cleanupOnFail: true
			}
		}

		containerapp: mxc.#App & {
			appName: "containerapp"
			appDesc: "container fixture"
			appFqdn: "containerapp.contract.test"
			flavor:  "small"
			tags:    ["fixture", "contract"]
			image: {
				repository: "ghcr.io/example/demo"
				tag:        "1.0.0"
			}
			ports: http: port: 8080
			expose: http: {
				target:       "ingress"
				ingressClass: "traefik"
			}
			storage: data: {size: "1Gi"}
			values: {replicas: 1}
			defaults: env: {APP_VAR: "1"}
			secrets: demo: {token: "reference"}
		}
	}
}

contractCatalog: catalog.#Bind & {
	cluster: contractCluster
}

contractFlux: flux.#Bind & {
	cluster: contractCluster
}
