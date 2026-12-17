// vim: set ts=2 sw=2 et :
package test

import (
	"github.com/epcim/mxc/adapters/flux"
	"github.com/epcim/mxc/adapters/kluctl"
	"github.com/epcim/mxc/schema/mxc"
)

// AD-035 fixture: the Flux adapter loads one structural defaults structure,
// treats every chart the same way, and its rendered HelmRelease is checked
// against the pinned CRD schema.
//
// The gate is `cue vet` alone. Expectations are CUE values, not shell filters:
// `assert` compares the actual output with the expected output, so a different
// value fails the vet and an absent field fails the selection.
fluxChartCluster: mxc.#Cluster & {
	clusterName: "flux-chart"
	environment: "test"
	network: {
		domain: "chart.test"
		vips:   {}
	}
	apps: demo: {
		// app-template values are projected from image/ports/expose EVEN WHEN
		// the app also declares explicit chart coordinates. Before AD-035 the
		// declared chart took the `_chartDef` branch and the derived values
		// were silently dropped.
		pinned: mxc.#App & {
			appName:      "pinned"
			valuesSchema: "#app-template"
			flux: helmChart: {
				repo:         "https://bjw-s-labs.github.io/helm-charts"
				chartName:    "app-template"
				chartVersion: "4.6.2"
				releaseName:  "pinned"
			}
			image: {
				repository: "ghcr.io/example/pinned"
				tag:        "1.0.0"
			}
			ports: {http: port: 8080}
			// AD-034 rule 4: the port-level fqdn is the most specific source
			// and must win over the app root.
			appFqdn: "root.chart.test"
			expose: {http: {target: "ingress", fqdn: "port.chart.test"}}
		}

		// A list-valued valuesSchema selects the same projection.
		listed: mxc.#App & {
			appName:      "listed"
			valuesSchema: ["#app-template", "extra"]
			// AD-041: an app enters the Flux projection iff it declares a `flux`
			// block. The app-template chart is synthesized, so the block holds
			// policy only.
			flux: {}
			image: {
				repository: "ghcr.io/example/listed"
				tag:        "2.0.0"
			}
			ports: {http: port: 9090}
			// No port fqdn: the app root is the fallback before the derived
			// <appName>.<domain>.
			appFqdn: "listed.chart.test"
			expose: {http: {target: "ingress"}}
		}

		// A plain upstream chart: no app-template projection, values pass
		// through unchanged, and the adapter default fills the engine block.
		upstream: mxc.#App & {
			appName: "upstream"
			flux: helmChart: {
				repo:         "https://traefik.github.io/charts"
				chartName:    "traefik"
				chartVersion: "34.2.0"
				namespace:    "kube-system"
			}
			values: deployment: replicas: 3
			// A charted app can reference a remote base (an operator's CRD
			// bundle). A local path is the kluctl-era convention and must be
			// filtered out: the per-app directory holds no such file, and a
			// missing resource fails the whole root build.
			kustomize: {
				namespace: "kube-system"
				resources: [
					"https://example.invalid/crds.yaml",
					"helm-rendered.yaml",
				]
			}
		}

		// #AppIdentity.kustomize.images is engine-neutral: Kluctl applies it in the
		// kustomization it renders, Flux maps it to the post-renderer. No
		// patches here, so the post-renderer must still be emitted.
		mirrored: mxc.#App & {
			appName: "mirrored"
			flux: helmChart: {
				repo:         "https://example.com/charts"
				chartName:    "mirrored"
				chartVersion: "1.0.0"
			}
			kustomize: {
				namespace: "mirror"
				images: [{
					name:    "ghcr.io/example/pinned"
					newName: "mirror.example.com/pinned"
					newTag:  "9.9.9"
				}]
			}
		}

		// Second app in the `mirror` namespace: a namespace can group several
		// apps, and the once-per-namespace Namespace file
		// (`.mxc/flux/apps/<ns>/namespaces.yaml`) must attach to exactly one
		// app entry — the lexicographically smallest `<ns>/<app>` key — while
		// no app payload embeds a Namespace document (a kustomize accumulation
		// registers a resource id only once).
		mirrored2: mxc.#App & {
			appName: "mirrored-2"
			flux: helmChart: {
				repo:         "https://example.com/charts"
				chartName:    "mirrored"
				chartVersion: "1.0.0"
				releaseName:  "mirrored-2"
				namespace:    "mirror"
			}
		}
	}
}

fluxChart: flux.#Bind & {
	cluster: fluxChartCluster
}

// The same app's kustomize block through the Kluctl adapter. It is a plain
// Kustomize document there: images and namespace, no Flux-specific field. The
// point of the assertion is portability of the data, not the Kluctl path.
fluxChartKluctl: kluctl.#AppAdapter & {
	spec:    fluxChartCluster.apps.demo.mirrored
	cluster: fluxChartCluster
}

// _specs is one HelmRelease spec per rendered app.
let _specs = {
	for k, app in fluxChart.adapters.flux.output.apps {
		"\(k)": [for m in app.manifests if m.kind == "HelmRelease" {m}][0].spec
	}
}

// _apps is the projected app entries, for the once-per-namespace assertions.
let _apps = fluxChart.adapters.flux.output.apps

// assert binds each actual value to its expected value, in CUE.
//
// `actual & expected` fails when the values differ, and selecting an absent
// field is an incomplete error, so both a wrong value and a missing value fail
// the vet. The two `len` checks prove that no extra key leaked in: a plain
// chart must not receive the app-template projection, and a post-renderer with
// only images must not carry an empty patches list.
assert: {
	upstreamInterval:        _specs["kube-system/upstream"].interval & "15m"
	upstreamCreateNamespace: _specs["kube-system/upstream"].install.createNamespace & true
	upstreamChart:           _specs["kube-system/upstream"].chart.spec.chart & "traefik"
	upstreamVersion:         _specs["kube-system/upstream"].chart.spec.version & "34.2.0"
	upstreamValues:          _specs["kube-system/upstream"].values & {deployment: replicas: 3}

	// A charted app's directory holds exactly one generated file, so only a
	// remote base from `kustomize.resources` is expressible there: the URL is
	// emitted verbatim (kustomize-controller fetches it at build) and the local
	// path is dropped (no such file exists in the payload directory).
	upstreamKustResources: _apps["kube-system/upstream"].files[".mxc/flux/apps/kube-system/upstream/kustomization.yaml"][0].resources & [
		"upstream.yaml",
		"https://example.invalid/crds.yaml",
	]

	pinnedChart:   _specs["pinned/pinned"].chart.spec.chart & "app-template"
	pinnedImage:   _specs["pinned/pinned"].values.controllers.main.containers.main.image.repository & "ghcr.io/example/pinned"
	pinnedPort:    _specs["pinned/pinned"].values.controllers.main.containers.main.ports[0].containerPort & 8080
	pinnedIngress: _specs["pinned/pinned"].values.ingress.http.enabled & true
	// AD-034 rule 4: port fqdn beats appFqdn; appFqdn beats the derived host.
	pinnedHost: _specs["pinned/pinned"].values.ingress.http.hosts[0].host & "port.chart.test"
	listedHost: _specs["listed/listed"].values.ingress.http.hosts[0].host & "listed.chart.test"

	listedChart: _specs["listed/listed"].chart.spec.chart & "app-template"
	listedImage: _specs["listed/listed"].values.controllers.main.containers.main.image.repository & "ghcr.io/example/listed"

	mirroredImages: _specs["mirror/mirrored"].postRenderers[0].kustomize.images & [{
		name:    "ghcr.io/example/pinned"
		newName: "mirror.example.com/pinned"
		newTag:  "9.9.9"
	}]
	kluctlImages: fluxChartKluctl.output.kustomize.images & [{
		name:    "ghcr.io/example/pinned"
		newName: "mirror.example.com/pinned"
		newTag:  "9.9.9"
	}]

	if len(_specs["kube-system/upstream"].values) != 1 {_|_}
	if len(_specs["mirror/mirrored"].postRenderers[0].kustomize) != 1 {_|_}

	// The once-per-namespace Namespace: no app payload embeds one, and the
	// single `.mxc/flux/apps/<ns>/namespaces.yaml` file attaches to the
	// lexicographically smallest `<ns>/<app>` key of its namespace.
	nsFreePayloads: [for k, a in _apps for m in a.manifests if m.kind == "Namespace" {k}] & []
	nsOwnerHasFile: _apps["mirror/mirrored"].files[".mxc/flux/apps/mirror/namespaces.yaml"] & [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata:   name: "mirror"
	}]
	nsFileOwners: [for k, a in _apps for f, docs in a.files if f == ".mxc/flux/apps/mirror/namespaces.yaml" {k}] & ["mirror/mirrored"]

	// The once-per-repository HelmRepository: no app payload embeds one; each
	// repository doc lives in its own ns-level file (`<ns>/helmrepo-<name>.yaml`),
	// owned by the app that declares it. Distinct repositories are distinct
	// files, so a single-app export never overwrites another app's declaration.
	repoFreePayloads: [for k, a in _apps for m in a.manifests if m.kind == "HelmRepository" {k}] & []
	mirroredRepoFile: _apps["mirror/mirrored"].files[".mxc/flux/apps/mirror/helmrepo-mirrored.yaml"] & [{
		apiVersion: "source.toolkit.fluxcd.io/v1"
		kind:       "HelmRepository"
		metadata: {
			name:      "mirrored"
			namespace: "mirror"
		}
	}]
	mirrored2RepoFile: _apps["mirror/mirrored-2"].files[".mxc/flux/apps/mirror/helmrepo-mirrored-2.yaml"] & [{
		apiVersion: "source.toolkit.fluxcd.io/v1"
		kind:       "HelmRepository"
		metadata: {
			name:      "mirrored-2"
			namespace: "mirror"
		}
	}]
}
