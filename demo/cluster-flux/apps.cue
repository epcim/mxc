// vim: set ts=2 sw=2 et :
package mxc

import (
	"github.com/epcim/mxc/schema/mxc"
)

// Each app states its plane by declaring that engine's block (AD-041): `flux:`
// puts it in the Flux projection, `kluctl:` in the kluctl project. There is no
// `adapter:` field and no neutral chart key — an app that declares neither is
// model-only and no engine renders it.
//
// The block also owns the chart coordinates, so the same chart can be carried by
// either engine without the adapter guessing: Flux reads `flux.helmChart` and
// never `kluctl.*`, kluctl reads the opposite.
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

		// Chart coordinates and release policy are separate blocks of the SAME
		// engine: `flux.helmChart` is where the chart comes from,
		// `flux.helmRelease` is how Flux drives it. A real cluster states the
		// policy once for every app in its `#FluxBase` mixin (commons.cue) and an
		// app overrides single keys; this demo writes it per app, so the shape is
		// visible in one file.
		whoami: mxc.#App & {
			appName: "whoami"
			kustomize: namespace: "default"
			// An APP-owned patch. It must APPEND after the cluster default
			// (`defaults.k8s.kustomize.patches`), never replace it: that is the
			// `appendPaths: ["k8s.kustomize.patches"]` rule in the adapter.
			kustomize: patches: [{
				target: labelSelector: "demo.example/app-owned=true"
				patch: """
					- op: add
					  path: /metadata/annotations/demo.example~1app-patch
					  value: "true"
					"""
			}]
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

		// Chart-less fixture: no chart coordinates, only a kustomize payload, so
		// the Flux adapter renders a Flux `Kustomization` CR (not a HelmRelease)
		// and writes the payload under `.mxc/flux/apps/<ns>/<app>/manifests/`.
		//
		// `flux.kustomization.path` is stated because the adapter's default points
		// at `./mxc-clusters/<clusterName>/...`, the real cluster's layout. A demo
		// that is not a cluster directory names its own path instead of relying on
		// a prefix it does not have.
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
			flux: kustomization: path: "./mxc/demo/cluster-flux/.mxc/flux/apps/metallb-demo/metallb-demo/manifests"
		}

		// Model-only fixture: no engine block, so no plane renders it. The point
		// of the app is the sizing tier — `#ResourcePresets` supplies `staging` and
		// `prod` cpu/memory values, a stack may override either tier in its local
		// `_flavor` map, and the instance selects one. Adding an engine block would
		// be a claim that this app deploys; it does not.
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
			// The values schema selects the app-template chart; the engine block
			// puts the app on the Flux plane and keeps the adapter's release
			// policy. Without it the app is modelled and never deployed.
			flux: {}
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

	// timoni plane fixture (AD-041, PoC A 2026-12-08): renders
	// .mxc/timoni/apps/web.yaml — a bundle fragment; fragments unify into one
	// bundle via `timoni bundle vet -f .mxc/timoni/apps/*.yaml`. The module ref
	// is a placeholder — swap to file://… for local module development.
	timoni: {
		web: mxc.#App & {
			appName: "web"
			timoni: {
				module:  "oci://ghcr.io/epcim-modules/web"
				version: "1.2.3"
				values: {
					replicas: 2
					service:  port: 8080
					message:  "resolved-by-mxc-compile"
				}
			}
		}
	}
}
