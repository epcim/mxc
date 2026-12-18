// vim: set ts=2 sw=2 et :
package mxc

import (
	"github.com/epcim/mxc/schema/external"
	fluxv2 "github.com/epcim/mxc/schema/external/flux/v2"
)

#SchemaRef: string | [...string]

// #AppIdentity is the minimal workload declaration: identity, team values,
// sizing, defaults, tags and secrets, without container intent:
// - appName / appDesc: Core human and machine identity
// - appFqdn: Optional routable DNS identifier (omitted for background/worker workloads)
// - values / context: Symmetric data payload for teams (supports both naming preferences)
// - flavor: Sizing / resource scaling overrides
// - defaults: Node-level defaults merged into the app (AD-030)
// - tags: Selection tags for build, diff, and deployment stages
// AD-034 rule 1: the contract is CLOSED. The facets are embedded, not
// unified: two closed definitions joined with `&` close to their
// intersection, which would reject every field the other does not declare.
// Embedding closes to the union of both and rejects only keys outside the
// contract.
#AppIdentity: {
	#WithSecrets

	appName: string

	// Optional human-readable description for catalog and inventory
	appDesc?: string

	// Root FQDN identifier for the application instance (defaults to appName.<cluster.domain> if exposed)
	appFqdn?: string

	// Primary type-safe configuration values surface
	values?: {
		[string]: _
	}

	// Extensible helm-values context block (symmetric alias to values for team flexibility)
	context?: {
		[string]: _
	}

	// Primary schema reference for values shape
	valuesSchema?: #SchemaRef

	// Reference(s) to the values-schema governing `context`'s shape (alias for valuesSchema)
	contextSchema?: #SchemaRef

	if context != _|_ {
		values: context
	}
	if contextSchema != _|_ {
		valuesSchema: contextSchema
	}

	// Flavor / sizing tier selector. The value must name a preset in the
	// stack's local `_flavor` map, for example `small`, `staging`, or `prod`.
	flavor?: #FlavorTier

	// Node-level defaults for this app (AD-030); the app value wins
	defaults?: #Defaults

	// Labels for the NAMESPACE object the Flux adapter emits once per
	// namespace (`.mxc/flux/apps/<ns>/namespaces.yaml`). Every app in the
	// namespace may contribute; the same key with two values is a conflict.
	// Use it for cluster-level settings that belong to the namespace, not to a
	// workload — PodSecurity is the reason it exists:
	//
	//   namespaceLabels: {"pod-security.kubernetes.io/enforce": "privileged"}
	//
	// An adapter without Namespace ownership ignores this field.
	namespaceLabels?: [string]: string

	// Logical tags for stack/feature grouping and cascading
	tags?: [...string]

	// Monitoring contract (AD-068 amendment): whether this workload's Ingress is
	// monitored by `uptime-kuma-operator`, and which HTTP status codes count as
	// healthy. The Flux adapter turns this into a HelmRelease postRenderer that
	// patches ONLY `kind: Ingress` — an annotation scheme, not a monitor list, so
	// the operator stays the single writer of monitors.
	//
	// Defaults are the useful ones: monitored, and `200-399,401` passes success,
	// redirects (the Auth0 gate answers 302 to browsers, homarr 307 to its login
	// page) and 401 (the gate answering a client that does not ask for HTML),
	// while any 5xx still fails.
	//
	//   monitoring: enabled: false          # e.g. a redirect-only host
	//   monitoring: acceptedStatusCodes: "200"   # an app that must answer 200
	//
	// kluctl-owned apps get nothing from this: `postRenderers` is a Flux feature.
	// Their Ingress annotation belongs in the chart values (the Cilium case).
	monitoring?: {
		enabled:              *true | bool
		acceptedStatusCodes?: *"200-399,401" | string
		interval?:            int
	}

	// AD-028 engine block: kluctl-specific parameters. Chart coordinates live
	// under `kluctl.helmChart`; there is no neutral chart key (AD-041/AD-042).
	kluctl?: {
		helmChart?: external.#HelmChartSpec
		...
	}

	// AD-028 engine block: Flux-specific parameters. Only the Flux adapter reads
	// this block. Stage C replaces the subset with the pinned CRD schema.
	//
	// Payload versus policy (AD-041): what to deploy lives in the shared
	// `kustomize` / chart keys. This block holds only how the Flux engine drives
	// that payload: HelmRelease policy for a chart, Kustomization policy for a
	// chart-less app.
	flux?: {
		// Engine-specific chart coordinates. Flux never reads `kluctl.*`:
		// `flux.helmChart` wins over the shared `#AppIdentity.helmChart`.
		helmChart?:     external.#HelmChartSpec
		helmRelease?:   fluxv2.#HelmReleaseSpec
		kustomization?: #FluxKustomization
		// Split the app into two Flux Kustomizations: `install` (Namespace,
		// HelmRepository, HelmRelease, wait) and `use` (custom resources,
		// secret projections, overlays) with `dependsOn` on `install`.
		// Required when the app's custom resources are typed by CRDs that the
		// SAME chart installs: Flux server-side dry-run validates a whole
		// Kustomization before applying any object, so one build carrying both
		// fails closed with `no matches for kind` and applies nothing.
		installStage: *false | bool
		...
	}

	// AD-028 engine block: timoni-specific parameters. Only the timoni plane
	// reads this block (engine-owned coordinates, AD-042). PoC A (2026-12-08):
	// `file://` module refs for local dev, `oci://` + version(+digest) for
	// published modules — never floating refs.
	timoni?: {
		// The bundle instance name — the ownership key (transferable with
		// --overwrite-ownership). Defaults to appName at projection.
		name?: string

		// Module ref: `oci://…` (published; pin version, digest optional) or
		// `file://…` (local dev; version/digest ignored, 0.0.0-devel).
		module?: string

		// Module version pin. Ignored for `file://` refs.
		version?: string

		// Instance values, validated by the module's own CUE schema at
		// `timoni bundle build` — a free second gate on MXC's resolved output.
		// When overriding images emit the FULL repository+tag+digest triple:
		// tag-only overrides silently pair with the module's stale static
		// digest (PoC A P1, 2026-12-08).
		values?: {[string]: _}

		// Instance namespace. Defaults to appName at projection (v1).
		namespace?: string
		...
	}
}

// #FluxKustomization is the policy half of a chart-less Flux deployment
// (AD-041). The payload (resources, overlays, patches) stays in `#AppIdentity.kustomize`.
// The adapter renders one `kustomize.toolkit.fluxcd.io/v1` Kustomization CR from
// this block; the exporter writes the payload under `manifests/`.
#FluxKustomization: {
	// Reconciliation interval of the Kustomization CR.
	interval: *"10m" | string

	// Garbage-collect resources removed from the payload.
	prune: *true | bool

	// Wait for the applied resources to become ready.
	wait: *true | bool

	// Force-apply resource updates (replace instead of patch).
	force: *false | bool

	// Namespace the payload is applied into. Empty means the app namespace.
	targetNamespace: *"" | string

	// Repository path of the payload, relative to the GitRepository root.
	// Empty means the derived default
	// `./mxc-clusters/<clusterName>/.flux/apps/<namespace>/<appName>/manifests`.
	path: *"" | string

	// Kustomizations that must be ready first. Values are objects with
	// `name` and optional `namespace`.
	dependsOn?: [...{name: string, namespace?: string, ...}]

	// Health checks evaluated after apply. Values are objects with `kind`,
	// optional `name` and `namespace`.
	healthChecks?: [...{kind: string, name?: string, namespace?: string, ...}]
}

// #EffectiveHelmChart resolves chart coordinates for renderer planes
// (catalog, helm, argocd, kluctl). Coordinates are engine-owned: kluctl first,
// then Flux. The Flux deployer does NOT use this helper; it reads
// `flux.helmChart` itself and never reads `kluctl.*`.
#EffectiveHelmChart: {
	// AD-034 rule 1: type the full #App, not the minimal #AppIdentity.
	// Adapters pass #BaseAppAdapter.spec, which is #App. The closed
	// #AppIdentity unified with a value that carries a container key
	// (kustomize, image, ...) closes to the intersection and the chart
	// coordinates silently read as absent.
	app: #App

	let _kluctl = [if app.kluctl != _|_ {app.kluctl}, {}][0]
	let _flux = [if app.flux != _|_ {app.flux}, {}][0]

	chart: [
		if _kluctl.helmChart != _|_ {_kluctl.helmChart},
		if _flux.helmChart != _|_ {_flux.helmChart},
		{},
	][0]
}

// #App is the full app contract: #AppIdentity plus container lifecycle,
// networking, storage and deployment escapes. This is what every adapter
// accepts (#BaseAppAdapter.spec). AD-034 rule 1: embedded, not unified, for
// the same closedness reason as #AppIdentity above — the union of both facets
// is the app contract, and a key outside it fails the vet instead of passing
// silently.
#App: {
	#AppIdentity
	#AppContainer
}

// #ResourcesSpec and #ResourcePresets are declared in workload.cue, in this
// package. The old file re-exported them from the mxc facet; that hop is now
// a self-reference and is removed.

// Deprecated alias of #App, kept for one release (see CHANGELOG).
#AppCore: #App
