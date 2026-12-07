// vim: set ts=2 sw=2 et :
package mxc

import (
	"github.com/epcim/mxc/schema/mxc"
)

cluster: apps: {
	// Infrastructure workloads (Native Upstream Helm Chart)
	infra: {
		traefik: mxc.#App & {
			appName: "traefik"
			kustomize: namespace: "kube-system"
			flux: helmChart: {
				repo:         "https://traefik.github.io/charts"
				chartName:    "traefik"
				chartVersion: "34.2.0"
				releaseName:  "traefik"
				namespace:    "kube-system"
			}
			ports: {
				web: port:       80
				websecure: port: 443
			}
			values: {
				deployment: replicas: 1
			}
		}

		// AD-028 Stage B fixture (PoC-A): nested engine blocks.
		// `helmChart` is the shared packaging key; `flux.helmRelease` is the
		// Flux-only policy block. Flux never reads `kluctl.*`.
		whoami: mxc.#App & {
			appName: "whoami"
			kustomize: namespace: "default"
			flux: helmChart: {
				repo:         "https://stefanprodan.github.io/podinfo"
				chartName:    "podinfo"
				chartVersion: "6.7.1"
				releaseName:  "whoami"
				namespace:    "default"
			}
			flux: helmRelease: {
				interval: "15m"
				upgrade: cleanupOnFail: true
			}
			values: replicas: 1
		}

		// Chart-less fixture: no chart coordinates, only a kustomize payload.
		// The Flux adapter renders a Flux `Kustomization` CR instead of a
		// HelmRelease, and stores the payload under `.mxc/flux/apps/...`.
		"metallb-demo": mxc.#App & {
			appName: "metallb-demo"
			kustomize: {
				namespace: "metallb-demo"
				resources: ["https://example.invalid/metallb-native.yaml"]
				overlays: [{
					apiVersion: "v1"
					kind:       "ConfigMap"
					metadata: {
						name:      "metallb-demo"
						namespace: "metallb-demo"
					}
					data: config: "demo"
				}]
			}
		}

		// Flavor tier example. The shared `#ResourcePresets` map provides
		// `staging` and `prod` cpu/memory values. A stack may override either
		// tier in its local `_flavor` map. The cluster instance selects the tier.
		worker: mxc.#App & {
			appName: "worker"
			kustomize: namespace: "infra"
			flavor:  string | *"prod"
			values: resources: mxc.#ResourcePresets[flavor]
		}
	}

	// Home / Application workloads (bjw-s app-template pattern)
	home: {
		podinfo: mxc.#App & {
			appName:      "podinfo"
			kustomize: namespace: "home"
			valuesSchema: "#app-template"
			image: {
				repository: "ghcr.io/stefanprodan/podinfo"
				tag:        "6.17.0"
			}
			ports: {
				http: port: 9898
			}
			expose: {
				http: {
					target: "ingress"
					fqdn:   "podinfo.\(cluster.network.domain)"
				}
			}
			values: {
				controllers: main: containers: main: {
					env: {
						PODINFO_UI_COLOR: "#34577c"
						PODINFO_BACKEND: secretKeyRef: {
							name: "podinfo-secrets"
							key:  "backend-token"
						}
					}
				}
			}
		}
	}
}
