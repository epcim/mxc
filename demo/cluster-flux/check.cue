// vim: set ts=2 sw=2 et :
package mxc

import "github.com/epcim/mxc/schema"

// The gate is `cue vet`. Every expectation is a CUE value: `actual & expected`
// fails when the value differs, and selecting a missing field fails the vet.
//
// Covered here (AD-041 / AD-042, and the once-per-namespace Namespace):
//   - a cluster satisfies the adapter facet;
//   - a charted app renders a HelmRelease and stores its files;
//   - a chart-less app renders a Flux Kustomization CR and a payload layer;
//   - no app payload embeds a Namespace; the Namespace is declared once per
//     namespace in `.mxc/flux/apps/<ns>/namespaces.yaml`.

// AD-042: the cluster-level context an app adapter reads.
facet: schema.#ClusterFacet & {
	clusterName: cluster.clusterName
	environment: cluster.environment
	network: domain: cluster.network.domain
	defaults: env: cluster.defaults.env
}

let _apps = adapters.flux.output.apps
let _raw = _apps["metallb-demo/metallb-demo"]
let _charted = _apps["default/whoami"]
let _timoni = adapters.timoni.output.apps["web/web"]

assert: {
	// Facet projection matches the cluster values it is derived from.
	facetName: facet.clusterName & "cluster-flux-demo"
	facetEnv:  facet.environment & "development"
	facetZone: facet.defaults.env.TZ & "Europe/Prague"

	// Charted app: HelmRelease only. The chart HelmRepository rides in
	// `nsShared` and is written once per namespace (AD-045), outside the app
	// payloads — like the Namespace.
	chartedKinds: [for m in _charted.manifests {m.kind}] & ["HelmRelease"]
	chartedInterval: _charted.manifests[0].spec.interval & "15m"
	chartedRepoShared: [for d in _charted.nsShared {d.kind}] & ["HelmRepository"]

	// Chart-less app: the Flux Kustomization CR only. The path is the demo's own
	// payload root, declared by the app's `flux.kustomization.path`; the adapter
	// default would name the real cluster's `./mxc-clusters/<name>/` layout.
	rawKinds: [for m in _raw.manifests {m.kind}] & ["Kustomization"]
	rawPath: [for m in _raw.manifests if m.kind == "Kustomization" {m.spec.path}][0] & "./mxc/demo/cluster-flux/.mxc/flux/apps/metallb-demo/metallb-demo/manifests"
	rawTarget: [for m in _raw.manifests if m.kind == "Kustomization" {m.spec.targetNamespace}][0] & "metallb-demo"
	rawPrune: [for m in _raw.manifests if m.kind == "Kustomization" {m.spec.prune}][0] & true

	// Every file path is declared by the adapter, relative to the cluster root.
	rawAppFile: _raw.files[".mxc/flux/apps/metallb-demo/metallb-demo/metallb-demo.yaml"] & _raw.manifests
	rawAppKust: _raw.files[".mxc/flux/apps/metallb-demo/metallb-demo/kustomization.yaml"][0].resources & ["metallb-demo.yaml"]
	rawPayloadKust: _raw.files[".mxc/flux/apps/metallb-demo/metallb-demo/manifests/kustomization.yaml"][0].resources & ["overlays.yaml", "https://example.invalid/metallb-native.yaml"]

	// The payload overlay is a real document, not a string blob.
	rawOverlay: _raw.files[".mxc/flux/apps/metallb-demo/metallb-demo/manifests/overlays.yaml"][0].kind & "ConfigMap"

	// A charted app still gets its per-app kustomization and app file.
	chartedAppKust: _charted.files[".mxc/flux/apps/default/whoami/kustomization.yaml"][0].resources & ["whoami.yaml"]

	// Once-per-namespace Namespace (kustomize build safety): no app payload
	// embeds a Namespace; each namespace's single namespaces.yaml file is
	// attached to its app entry by the projection.
	nsFreePayloads: [for k, a in _apps for m in a.manifests if m.kind == "Namespace" {k}] & []
	chartedNsFile: _charted.files[".mxc/flux/apps/default/namespaces.yaml"] & [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata:   name: "default"
	}]
	rawNsFile: _raw.files[".mxc/flux/apps/metallb-demo/namespaces.yaml"] & [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata:   name: "metallb-demo"
	}]

	// The timoni plane (PoC A, 2026-12-08): one bundle fragment per bound app;
	// the head owner (sole timoni app here) carries apiVersion + name.
	timoniModule:    _timoni.manifests[0].bundle.instances.web.module.url & "oci://ghcr.io/epcim-modules/web"
	timoniVersion:   _timoni.manifests[0].bundle.instances.web.module.version & "1.2.3"
	timoniNamespace: _timoni.manifests[0].bundle.instances.web.namespace & "web"
	timoniHead:      _timoni.manifests[0].bundle.apiVersion & "v1alpha1"
	timoniHeadName:  _timoni.manifests[0].bundle.name & "cluster-flux-demo"
	timoniFile:      _timoni.files[".mxc/timoni/apps/web.yaml"][0].bundle.instances.web.values.replicas & 2
}
