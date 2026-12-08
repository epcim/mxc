// vim: set ts=2 sw=2 et :
package mxc

import (
	"github.com/epcim/mxc/schema/mxc"
)

// Three apps, the three shapes the kluctl plane meets on a real cluster
// (mxc-clusters/home): a chart it installs and owns, a chart-less kustomize
// payload, and an app that names both engines.
cluster: apps: infra: {
	// Charted: `kluctl.helmChart` is the plane-owned chart coordinate. The
	// plane must leave with a CONCRETE `skipPrePull: true` (the adapter
	// fixture sets it), otherwise kluctl looks for a project-local
	// `.helm-charts/` dir that only `kluctl helm-pull` creates and dies with
	// "can't determine pulled chart dir".
	traefik: mxc.#App & {
		appName: "traefik"
		kustomize: namespace: "kube-system"
		kluctl: helmChart: {
			repo:         "https://traefik.github.io/charts"
			chartName:    "traefik"
			chartVersion: "34.2.0"
			releaseName:  "traefik"
			namespace:    "kube-system"
		}
		values: {
			deployment: replicas: 1
			service: type:        "ClusterIP"
		}
	}

	// Chart-less: an empty `kluctl: {}` declares the plane and nothing else.
	// Its payload is a kustomize resource list, so the plane must emit no
	// `helm-rendered.yaml` placeholder: kluctl rejects a rendered
	// helm-chart.yml that has no chart in it, and a kustomization pointing at
	// a file nobody writes fails the deploy.
	"network-policies": mxc.#App & {
		appName: "network-policies"
		kluctl: {}
		kustomize: {
			namespace: "kluctl-demo"
			overlays: [{
				apiVersion: "networking.k8s.io/v1"
				kind:       "NetworkPolicy"
				metadata: {
					name:      "default-deny-ingress"
					namespace: "kluctl-demo"
				}
				spec: {
					podSelector: {}
					policyTypes: ["Ingress"]
				}
			}]
		}
	}

	// Both planes on one app. This is the shape that cost a cluster outage: the
	// flux and kluctl exports each render this app into their own output tree,
	// and a cluster that applies both fights over the same release
	// (helm-controller: "conflict with ..."). Keep it here as the visible
	// warning — a plane declaration selects WHO deploys, so declare one, unless
	// the two outputs really go to two clusters.
	podinfo: mxc.#App & {
		appName: "podinfo"
		kustomize: namespace: "kluctl-demo"
		kluctl: helmChart: {
			repo:         "https://stefanprodan.github.io/podinfo"
			chartName:    "podinfo"
			chartVersion: "6.7.1"
			releaseName:  "podinfo"
			namespace:    "kluctl-demo"
		}
		flux: {
			helmChart: {
				repo:         "https://stefanprodan.github.io/podinfo"
				chartName:    "podinfo"
				chartVersion: "6.7.1"
				releaseName:  "podinfo"
				namespace:    "kluctl-demo"
			}
			helmRelease: {
				interval: "15m"
				upgrade: cleanupOnFail: true
			}
		}
		values: replicas: 1
	}
}
