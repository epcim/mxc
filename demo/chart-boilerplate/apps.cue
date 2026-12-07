// vim: set ts=2 sw=2 et :
package mxc

import (
	_local "github.com/epcim/mxc/demo/chart-boilerplate/local"
)

// Two workloads, one boilerplate. The chart is different in each case; what
// the cluster repeats is the same.
cluster: apps: demo: {
	// A native upstream chart. The only cluster-specific line is the
	// namespace; everything else comes from the boilerplate, and the chart
	// values come from the app.
	traefik: _local.#ChartBoilerplate & {
		appName: "traefik"
		kustomize: namespace: "kube-system"
		flux: helmChart: {
			repo:         "https://traefik.github.io/charts"
			chartName:    "traefik"
			chartVersion: "34.2.0"
			releaseName:  "traefik"
		}
		values: {
			deployment: replicas: 2
			providers: kubernetesIngress: ingressClass: cluster.defaults.k8s.ingress.class
		}
	}

	// app-template gets the same boilerplate. Container intent stays on the
	// app (`image`, `ports`, `expose`); coordinates come from the app-template
	// default chart, so this app does not name a chart at all.
	//
	// `flux.HelmRelease.interval` is the per-key override: the boilerplate
	// says 15m, this app says 5m, and the app wins.
	portal: _local.#ChartBoilerplate & {
		appName:      "portal"
		valuesSchema: "#app-template"
		kustomize: namespace: "home"
		flux: helmRelease: interval: "5m"
		image: {
			repository: "ghcr.io/example/portal"
			tag:        "1.2.3"
		}
		ports: http: port: 8080
		expose: http: {
			target: "ingress"
			fqdn:   endpoints.portal
		}
		values: controllers: main: containers: main: env: {
			AUTH_URL: endpoints.auth
			OTEL_URL: endpoints.otel
		}
	}
}
