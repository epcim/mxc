// vim: set ts=2 sw=2 et :
package flux

import (
	"encoding/yaml"
	"list"
	"strings"
	"github.com/epcim/mxc/schema"
	fluxv2 "github.com/epcim/mxc/schema/external/flux/v2"
	"github.com/epcim/mxc/adapters/helm/app-template:app_template"
	"github.com/epcim/mxc/adapters/secrets/dispatch"
)

// #AppAdapter handles the projection of a single workload into Flux 2.x custom resources.
#AppAdapter: S=schema.#BaseAppAdapter & {
	// valuesSchema is `string | [...string]`; normalize before comparing.
	// A raw `== "#app-template"` test fails on the list form.
	let _valuesSchemaList = [
		if (S.spec.valuesSchema & string) != _|_ {[S.spec.valuesSchema]},
		if (S.spec.valuesSchema & [...string]) != _|_ {S.spec.valuesSchema},
		[],
	][0]
	let _isAppTemplate = list.Contains(_valuesSchemaList, "#app-template")

	// Structural defaults first (AD-035): load one defaults struct, then unify.
	// There is no per-key `[if x != _|_ {x}, fallback][0]` below.
	// Chart coordinates: Flux reads its OWN engine key only. It never reads
	// `kluctl.*` and there is no neutral chart key (AD-041/AD-042).
	let _fluxBlock = [if S.spec.flux != _|_ {S.spec.flux}, {}][0]
	let _fluxChart = [if _fluxBlock.helmChart != _|_ {_fluxBlock.helmChart}, {}][0]
	let _chart = #ChartDefaults & _fluxChart
	let _chartRelease = [if _chart.releaseName != "" {_chart.releaseName}, S.spec.appName][0]
	let _values = (S.spec & {values: {}}).values
	let _hasCustomChart = _chart.repo != "" && _chart.chartName != ""

	// A chart-less app gets a Flux Kustomization. Derive the predicate from the
	// same concrete booleans that build `_chartDef`: comparing `_chartDef` to
	// null is invalid when it is a struct.
	let _chartless = !(_hasCustomChart || _isAppTemplate)

	// Opt-in install/use split (`flux.installStage`). A charted app whose custom
	// resources are typed by CRDs that the same chart installs cannot live in one
	// Kustomization: Flux server-side dry-run validates every object first, so the
	// CR fails with `no matches for kind` and NOTHING is applied. The split emits
	// two payloads and two Kustomization CRs:
	//
	//   install -> Namespace, HelmRepository, HelmRelease   (wait: true)
	//   use     -> secret projections + overlays + extras    (dependsOn: install)
	//
	// Helm creates the CRDs during `install`; the root Kustomization only applies
	// the two Kustomization CRs, never the CRs themselves.
	let _stagePolicy = (S.spec & {flux: {installStage: *false | bool}}).flux.installStage
	let _staged = _stagePolicy && !_chartless

	// Applicability is adapter-owned (AD-041) and keyed on Flux's OWN
	// engine block only (AD-042: Flux never reads `kluctl.*`). An app
	// enters the flux projection iff it declares a `flux` block —
	// supplied by `#FluxBase` (commons.cue) or explicitly
	// (`flux: helmChart: {...}` in an app package). Plane selection
	// lives in the cluster's instance mixins, never in adapter-side
	// heuristics about other planes' keys: apps on the kluctl plane
	// declare no flux block, so they are absent here by construction.
	// Chartless flux apps opt in with `flux: kustomization: {...}`
	// (#FluxBase leaves it open).
	// PRESENCE test must be a DIRECT read — `spec.flux != _|_`, never
	// the `(spec & {flux: {}}).flux` shape: unifying with the empty
	// shape returns {} for absent fields, which is always truthy and
	// would render EVERY app (vaultwarden-class regression, 2026-11-23).
	let _fluxApp = S.spec.flux != _|_

	// AD-028 Stage C (C2): the Flux engine block is read, not decorative.
	//
	// Merge rule (AD-030, user decision 2026-11-16): one nearest-wins merge over
	// a nearest-first chain, NEVER key-by-key plumbing in the adapter. Order:
	// the app's engine block, then the cluster `defaults.flux`, then the
	// adapter default. The adapter default is concrete data (#HelmReleaseDefaults),
	// because #MergeDomain owns the list rule and needs concrete maps.
	let _appHelmRelease = (S.spec & {flux: {helmRelease: {}}}).flux.helmRelease

	// Read the merged defaults field, not a unification of S: unifying the
	// adapter with a literal is a structural cycle.
	let _nodeDefaults = [if S.defaults != _|_ {S.defaults}, {}][0]
	let _clusterHelmRelease = (_nodeDefaults & {flux: {helmRelease: {}}}).flux.helmRelease
	let _hrSpec = (schema.#MergeDomain & {
		"maps": [
			[if len(_appHelmRelease) > 0 {_appHelmRelease}, {}][0],
			[if len(_clusterHelmRelease) > 0 {_clusterHelmRelease}, {}][0],
			#HelmReleaseDefaults,
		]
		"domain": "flux.helmRelease"
		"appendPaths": []
	}).out

	// AD-030 merge chain for the kustomize inputs: the APP block wins, then the
	// cluster's `defaults.k8s.kustomize`, then the adapter default. `patches`
	// APPENDS, so a cluster-wide patch (a host pin, a shared label) survives an
	// app that declares its own — the list-replace trap this domain rules out.
	// Before this merge, `defaults.k8s.kustomize` was typed but never read.
	let _appKust = (S.spec & {kustomize: {}}).kustomize
	let _nodeKust = (_nodeDefaults & {k8s: kustomize: {}}).k8s.kustomize
	let _kust = (schema.#MergeDomain & {
		"maps": [
			[if len(_appKust) > 0 {_appKust}, {}][0],
			[if len(_nodeKust) > 0 {_nodeKust}, {}][0],
			#KustomizeDefaults,
		]
		"domain":      "k8s.kustomize"
		"appendPaths": ["k8s.kustomize.patches"]
	}).out

	// Secrets dispatch (AD-025): #AppIdentity.secrets bindings are processed by the
	// secrets adapters; this adapter only composes their output. The dispatch
	// field is `secrets` (a map of named bindings), and the value is passed
	// through a let to avoid the `field: field` self-name collision.
	let _secretSpec = (S.spec & {secrets: {}}).secrets

	// The app's effective namespace — needed by the secrets dispatch for
	// the target Secret's namespace (the workload reads it there).
	// Computed BEFORE the dispatch call so the secret projection can
	// derive the correct target namespace (kustomize > chart > appName).
	let _ns = [
		if _kust.namespace != "" {_kust.namespace},
		if _chart.namespace != "" {_chart.namespace},
		S.spec.appName,
	][0]

	let _secretProj = (dispatch.#Projection & {
		appName:   S.spec.appName
		namespace: _ns
		secrets:   _secretSpec
	}).output
	let _allPatches = list.Concat([_kust.patches, _secretProj.patches])

	// Monitoring contract → a postRenderer patch on INGRESS OBJECTS ONLY.
	// Strategic-merge, not JSON6902 `add`: `add` on /metadata/annotations fails
	// when the chart rendered no annotations map, while a merge patch always
	// lands and keeps the chart's own keys.
	let _monitoring = [if S.spec.monitoring != _|_ {S.spec.monitoring}, {}][0]
	let _monEnabled = (_monitoring & {enabled: *true | bool}).enabled
	let _monCodes = (_monitoring & {acceptedStatusCodes: *"200-399,401" | string}).acceptedStatusCodes
	// The Flux CRD types `postRenderers[].kustomize.patches[].patch` as a STRING.
	// JSON6902 (an op list), NOT a strategic-merge object: an SM patch is matched
	// by `metadata.name`, and a chart-generated Ingress name is unknown to the
	// model, so `target: {kind: Ingress}` + SM fails with
	//   unable to parse SM or JSON patch
	// (measured with kubectl kustomize). The op list applies to EVERY matching
	// object and creates the annotations map when the chart rendered none.
	let _monitoringPatches = [{
		target: kind: "Ingress"
		patch: """
			- op: add
			  path: /metadata/annotations/uptime-kuma.io~1enabled
			  value: "true"
			- op: add
			  path: /metadata/annotations/http.uptime-kuma.io~1accepted-statuscodes
			  value: "\(_monCodes)"
			""" + "\n"
	}]

	let _specOverlays = [
		if S.spec.overlays != _|_ {S.spec.overlays},
		if _kust.overlays != null {_kust.overlays},
		null,
	][0]

	// Chart-less payload (AD-041). The shared `kustomize` key carries both the
	// payload (resources, overlays) and the transformers (patches, images). A
	// charted app renders it inside the HelmRelease; a chart-less app renders it
	// as its own manifests/ kustomization.
	let _kustomizeSpec = [if S.spec.kustomize != _|_ {S.spec.kustomize}, {}][0]
	let _kustResources = [if _kustomizeSpec.resources != _|_ {_kustomizeSpec.resources}, []][0]
	let _appOverlays = [for o in [if (_specOverlays & [...]) != _|_ {_specOverlays}, []][0] {o}]
	let _payloadResources = list.Concat([_appOverlays, _secretProj.resources])

	// Flux Kustomization policy for a chart-less app. `#FluxKustomization`
	// carries the defaults, so an absent app block keeps them.
	let _kcPolicy = (S.spec & {flux: {kustomization: {}}}).flux.kustomization
	let _kcTargetNs = [if _kcPolicy.targetNamespace != "" {_kcPolicy.targetNamespace}, _ns][0]

	// Cluster-relative store of this plane. The ADAPTER owns this layout and
	// tells the deployer controller where to read it (`spec.path`).
	let _appRel = ".mxc/flux/apps/\(_ns)/\(S.spec.appName)"
	let _kcPath = [
		if _kcPolicy.path != "" {_kcPolicy.path},
		"./mxc-clusters/\(S.cluster.clusterName)/\(_appRel)/manifests",
	][0]

	// Chart binding. A declared chart wins on coordinates. The app-template
	// projection still supplies the values payload whenever the values schema
	// says app-template, even with explicit coordinates: coordinates and values
	// shape are independent decisions.
	let _appTemplateValues = (app_template.#Projection & {
		"appSpec": S.spec
		"cluster": S.cluster
	}).output
	let _appTemplateChart = app_template.#DefaultChart & {
		releaseName: S.spec.appName
		namespace:   _ns
		repoName:    "bjw-s-labs"
		values:      _appTemplateValues
	}
	let _chartDef = [
		if _hasCustomChart {
			{
				// Copy the defaulted coordinates, then override the two
				// derived names and add the values payload.
				for k, v in _chart if k != "releaseName" {"\(k)": v}
				releaseName: _chartRelease
				repoName:    S.spec.appName
				values: [if _isAppTemplate {_appTemplateValues}, _values][0]
			}
		},
		if _isAppTemplate {_appTemplateChart},
		null,
	][0]

	// A secret-derived patch needs a target to attach to. A charted app attaches
	// it through the HelmRelease postRenderers. A chart-less app attaches it to
	// its own payload kustomization, so it needs some payload to patch.
	if len(_secretProj.patches) > 0 && _chartless && len(_kust.patches) == 0 && len(_payloadResources) == 0 && len(_kustResources) == 0 {
		_|_
	}

	// 1. HelmRepository definition
	let _helmRepo = [
		if !_chartless {
			[{
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "HelmRepository"
				metadata: {
					name:      _chartDef.repoName
					namespace: _ns
				}
				spec: {
					interval: "1h"
					url:      _chartDef.repo
					if strings.HasPrefix(_chartDef.repo, "oci://") {
						type: "oci"
					}
				}
			}]
		},
		[],
	][0]

	// 2. HelmRelease definition (with optional Kustomize + secret postRenderers)
	let _helmRelease = [
		if !_chartless {
			[{
				apiVersion: "helm.toolkit.fluxcd.io/v2"
				kind:       "HelmRelease"
				metadata: {
					name:      _chartDef.releaseName
					namespace: _ns
				}
				// The rendered spec is checked against the pinned HelmRelease
				// schema (AD-028 C2). A field the CRD does not have fails here,
				// not in the cluster.
				spec: (_hrSpec & fluxv2.#HelmReleaseSpec) & {
					chart: spec: {
						chart:   _chartDef.chartName
						version: _chartDef.chartVersion
						sourceRef: {
							kind:      "HelmRepository"
							name:      _chartDef.repoName
							namespace: _ns
						}
					}
					values: _chartDef.values
					// The Kustomize TRANSFORMER half of #AppIdentity.kustomize is the
					// Flux post-renderer: patches and images. Kluctl gets the
					// same fields through the kustomization.yml it applies
					// itself, so an app writes them once. The monitoring patch is a
					// SECOND renderer entry: keeping it out of _allPatches leaves the
					// chart-less payload path untouched.
					if len(_allPatches) > 0 || len(_kust.images) > 0 || _monEnabled {
						postRenderers: [
							if len(_allPatches) > 0 || len(_kust.images) > 0 {{
								kustomize: {
									if len(_allPatches) > 0 {patches: _allPatches}
									if len(_kust.images) > 0 {images: _kust.images}
								}
							}},
							if _monEnabled {{
								kustomize: patches: _monitoringPatches
							}},
						]
					}
				}
			}]
		},
		[],
	][0]

	// 3. Extra overlays/manifests (charted apps only; a chart-less app carries
	// them in its payload)
	//
	// Namespace stamping: an overlay doc of a core NAMESPACED kind without a
	// namespace would fail the cluster apply ("namespace not specified") —
	// the live flux-system reconciliation hit exactly this with a package
	// ServiceAccount. Packages stay namespace-agnostic; the projection
	// defaults such docs to the app namespace. An explicit namespace always
	// wins (soft disjunction). Custom resources are left untouched (their
	// scope is unknown to the projection).
	let _coreNamespaced = {
		ServiceAccount:        true
		ConfigMap:             true
		Secret:                true
		Service:               true
		Endpoints:             true
		Pod:                   true
		Deployment:            true
		StatefulSet:           true
		DaemonSet:             true
		ReplicaSet:            true
		Job:                   true
		CronJob:               true
		Ingress:               true
		NetworkPolicy:         true
		PersistentVolumeClaim: true
		Role:                  true
		RoleBinding:           true
		ResourceQuota:         true
		LimitRange:            true
	}
	let _extraManifests = [
		if _specOverlays != null {
			[for o in [
				if (_specOverlays & [...]) != _|_ {_specOverlays},
				[],
			][0] {
				o & {
					if (o & {kind: string}).kind != _|_ && _coreNamespaced[(o & {kind: string}).kind] != _|_ {
						metadata: namespace: string | *_ns
					}
				}
			}]
		},
		[],
	][0]

	// 4. Flux Kustomization for a chart-less app. Payload and policy are split:
	// the CR holds only the policy and a path to the rendered payload.
	let _fluxKustomization = [
		if _chartless {
			[{
				apiVersion: "kustomize.toolkit.fluxcd.io/v1"
				kind:       "Kustomization"
				metadata: {
					name:      S.spec.appName
					namespace: _ns
				}
				spec: {
					interval:        _kcPolicy.interval
					prune:           _kcPolicy.prune
					wait:            _kcPolicy.wait
					force:           _kcPolicy.force
					targetNamespace: _kcTargetNs
					path:            _kcPath
					sourceRef: {
						kind:      "GitRepository"
						name:      "flux-system"
						namespace: "flux-system"
					}
					if _kcPolicy.dependsOn != _|_ {dependsOn: _kcPolicy.dependsOn}
					if _kcPolicy.healthChecks != _|_ {healthChecks: _kcPolicy.healthChecks}
				}
			}]
		},
		[],
	][0]

	// Resources applied AFTER the chart exists (the `use` half of a staged app).
	let _useManifests = list.Concat([_secretProj.resources, _extraManifests])

	// The install half of a staged app: the chart plus what the chart needs to
	// exist. It goes to the SHARED bootstrap directory, which one Flux
	// Kustomization applies before the root build (`gotk-sync.yaml`). One shared
	// stage orders every CRD-providing chart at once, so a consumer app in the
	// root build never races an operator it depends on.
	// No Namespace object here: the apps aggregator owns every Namespace once, and a
	// second copy in the bootstrap stage breaks the build with "may not add resource
	// with an already registered id: Namespace.v1.[noGrp]/<ns>". HelmReleases carry
	// install.createNamespace, so the release creates it if the root stage is late.
	let _bootstrapDocs = list.Concat([_helmRepo, _helmRelease])

	// One app file: a charted app owns its resources inline, a chart-less app owns
	// only the Kustomization CR. No Namespace and no HelmRepository here:
	// #Projection declares them once per namespace (`<ns>/namespaces.yaml`,
	// `<ns>/helmrepo-<name>.yaml`), because a kustomize accumulation registers
	// a resource id only once (per-app copies would fail the whole root build
	// for any multi-app namespace).
	let _manifests = [
		if !_chartless && !_staged {
			list.Concat([_helmRelease, _secretProj.resources, _extraManifests])
		},
		if _staged {_useManifests},
		if _chartless {_fluxKustomization},
		[],
	][0]

	// The files this adapter stores for the deployer. Paths are relative to
	// the CLUSTER ROOT; MXC writes them verbatim. The adapter also configures
	// the controller (Flux Kustomization `spec.path`) to read the payload here.
	// Remote resources: a charted app's directory holds exactly one generated
	// file (`<app>.yaml`), so the only resource a `kustomize.resources` entry can
	// name there is a remote base — an operator's CRD bundle, for example.
	// kustomize-controller fetches it at build (remote bases are enabled; the
	// helm-controller `crds` policy and a vendored file are the alternatives,
	// and neither fits a chart that ships no CRDs). Local paths are skipped:
	// they are the kluctl-era convention (`helm-rendered.yaml`, `overlays/*.yml`)
	// and belong to the chart-less plane's `manifests/kustomization.yaml`.
	let _remoteKustResources = [for r in _kustResources if strings.HasPrefix(r, "http") {r}]

	let _perAppKustomization = {
		apiVersion: "kustomize.config.k8s.io/v1beta1"
		kind:       "Kustomization"
		// Only the app file. SOPS secret files are ROOT-kustomization
		// resources: kustomize's root-only load restriction forbids the app
		// kustomization from escaping its directory (../../.. refs fail the
		// whole root build), and the accumulated tree must declare each
		// document exactly once — the root kustomization already lists
		// secrets/*.
		// A staged app keeps its install half in the bootstrap stage, so its own
		// directory can be empty (traefik: values only). Listing a file the adapter
		// no longer emits leaves a stale manifest in the root build.
		if !_staged {
			resources: list.Concat([["\(S.spec.appName).yaml"], _remoteKustResources])
		}
		// A staged app has no payload file, but the directory is still indexed by
		// the apps aggregator. An EMPTY kustomization.yaml makes `kustomize build`
		// fail ("kustomization.yaml is empty"), so declare the empty list.
		if _staged {
			resources: []
		}
	}
	let _payloadResourcesList = list.Concat([
		[if len(_payloadResources) > 0 {"overlays.yaml"}],
		_kustResources,
	])
	let _payloadKustomization = {
		apiVersion: "kustomize.config.k8s.io/v1beta1"
		kind:       "Kustomization"
		namespace:  _ns




		if len(_payloadResourcesList) > 0 {resources: _payloadResourcesList}
		if len(_allPatches) > 0 {
			patches: [for p in _allPatches {
				target: p.target
				// A JSON6902 patch is already a string; a strategic-merge patch
				// is a CUE document. Marshal only the document.
				patch: [
					if (p.patch & string) != _|_ {p.patch},
					yaml.Marshal(p.patch),
				][0]
			}]
		}
		if len(_kust.images) > 0 {images: _kust.images}
	}

	output: {
		// Applicability (AD-041/AD-042): an app renders in flux iff it
		// declares a `flux` block. Plane selection is instance-side
		// (#FluxBase vs #KluctlBase); the adapter never inspects other
		// planes' keys.
		render:        _fluxApp
		appName:       S.spec.appName
		namespace:     _ns
		// Namespace labels this app contributes to the once-per-namespace
		// `namespaces.yaml` (stage 2 collects them from every app in the same
		// namespace). Adapter metadata only — it never enters a payload
		// document.
		nsLabels: (S.spec & {namespaceLabels: {}}).namespaceLabels
		manifests:     _manifests
		staged:        _staged
		resourceFiles: _secretProj.resourceFiles
		patches:       _allPatches
		// Namespace-shared objects this app declares (its chart
		// HelmRepository). #Projection aggregates them once per namespace;
		// app payloads do not embed them (kustomize resource-id uniqueness).
		nsShared: _helmRepo
		files: {
			if !_staged {
				"\(_appRel)/\(S.spec.appName).yaml": _manifests
			}
			if _staged {
				".mxc/flux/bootstrap/\(_ns)/\(S.spec.appName).yaml": _bootstrapDocs
			}
			"\(_appRel)/kustomization.yaml": [_perAppKustomization]
			if _chartless {
				"\(_appRel)/manifests/overlays.yaml": _payloadResources
				"\(_appRel)/manifests/kustomization.yaml": [_payloadKustomization]
			}
		}
	}
}

// #Projection projects a ClusterConfig into flat parameters and manifests for Flux 2.x.
//
// appFilter is an optional selector for single-app exports. It filters before the
// per-app #AppAdapter work, so a filtered export does not pay for the other apps.
// Accept a bare app name ("renovate") or a "category/app" key ("cicd/renovate").
#Projection: P=schema.#BaseProjection & {
	// AD-042: pass only the cluster-level context an app adapter reads, never
	// the whole app inventory.
	let _facet = {
		clusterName: P.cluster.clusterName
		environment: P.cluster.environment
		if P.cluster.domain != _|_ {domain: P.cluster.domain}
		if P.cluster.network != _|_ {network: {domain: P.cluster.network.domain}}
		if P.cluster.defaults != _|_ {defaults: P.cluster.defaults}
		if P.cluster.env != _|_ {env: P.cluster.env}
	}

	appFilter?: string
	let _filter = (P & {appFilter: *"" | string}).appFilter

	// Stage 1: the per-app projection. No app payload embeds a Namespace;
	// the once-per-namespace declaration is attached in stage 2.
	let _apps = {
		for catKey, catApps in P.cluster.apps {
			for appKey, appSpec in catApps
			if _filter == "" || _filter == appKey || _filter == "\(catKey)/\(appKey)" {
				let _appRes = (#AppAdapter & {
					spec:    appSpec
					cluster: _facet
				}).output
				if _appRes.render {
					"\(_appRes.namespace)/\(_appRes.appName)": _appRes
				}
			}
		}
	}

	// The once-per-namespace Namespace owner. A kustomize accumulation
	// registers a resource id only once, so a multi-app namespace gets its
	// Namespace from exactly one file, `.mxc/flux/apps/<ns>/namespaces.yaml`,
	// carried by the lexicographically smallest `<ns>/<app>` entry. Under
	// appFilter the filtered set is the whole projection, so a single-app
	// export still writes the ns file for that app's namespace.
	let _nsFileOwner = {
		for k, a in _apps {
			if len([for k2, a2 in _apps if a2.namespace == a.namespace && k2 != k && k2 < k {k2}]) == 0 {
				"\(a.namespace)": k
			}
		}
	}

	// Labels for the once-per-namespace Namespace object, merged from every app
	// that declares `namespaceLabels` in that namespace. Two apps giving the
	// same key different values is a unification conflict — deliberate: a
	// namespace has one PodSecurity level, not two.
	let _nsLabels = {
		for k, a in _apps {
			for lbl, v in a.nsLabels {
				"\(a.namespace)": "\(lbl)": v
			}
		}
	}

	// The once-per-repository owner. Shared chart repositories (for example the
	// app-template `bjw-s-labs`) are declared by many apps of one namespace;
	// the lexicographically smallest declaring app owns the file
	// `.mxc/flux/apps/<ns>/helmrepo-<name>.yaml`. One file PER REPOSITORY:
	// distinct repositories are distinct files, so a single-app export never
	// overwrites another app's repository declaration.
	let _repoFileOwner = {
		for k, a in _apps {
			for d in a.nsShared {
				if len([for k2, a2 in _apps for d2 in a2.nsShared
					if a2.namespace == a.namespace && d2.metadata.name == d.metadata.name && k2 != k && k2 < k {k2}]) == 0 {
					"\(a.namespace)/\(d.metadata.name)": k
				}
			}
		}
	}

	// The bootstrap stage aggregates the install halves of every staged app.
	// Its kustomization.yaml is produced by the export recipe (find + sorted
	// list), NOT here: any CUE value that enumerates _apps while building an
	// app's own `files` is a cycle, and the aggregator belongs to one of those
	// apps.

	// Stage 2: attach the namespace-level shared files to their owners by
	// unification. Every adapter-declared file of the entry stays untouched.
	apps: {
		for k, a in _apps {
			"\(k)": a & {
				if _nsFileOwner["\(a.namespace)"] == k {
					files: {".mxc/flux/apps/\(a.namespace)/namespaces.yaml": [{
						apiVersion: "v1"
						kind:       "Namespace"
						metadata: {
							name: a.namespace
							// Pre-unified with the empty shape: a namespace
							// without labels has no key in _nsLabels, and
							// selecting an absent optional field is a bottom.
							let _lbls = (_nsLabels & {"\(a.namespace)": {}})["\(a.namespace)"]
							if len(_lbls) > 0 {
								labels: _lbls
							}
						}
					}]}
				}
				for d in a.nsShared {
					if _repoFileOwner["\(a.namespace)/\(d.metadata.name)"] == k {
						files: {".mxc/flux/apps/\(a.namespace)/helmrepo-\(d.metadata.name).yaml": [d]}
					}
				}
			}
		}
	}

	output: {
		"apps": apps
	}
}
