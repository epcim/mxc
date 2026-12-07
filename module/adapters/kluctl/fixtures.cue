// vim: set ts=2 sw=2 et :
// Note: This fixtures file is used to simplify the main projection.cue file by extracting
// complex template default coordinates, storage overlays, and polymorphic values mappings.
// Using a separate fixtures file is completely optional; all definitions unify into #AppAdapter.
package kluctl

// #AppAdapter extensions for storage, Helm chart defaults, and polymorphic values context mappings.
#AppAdapter: S={
	spec:          _
	cluster?:      _
	domain?:       string
	ingressClass?: string
	annotations?: [string]: string

	// Engine-owned chart coordinates: the kluctl plane reads ONLY
	// `kluctl.helmChart`. Never use the engine-neutral #EffectiveHelmChart
	// helper — it also reads other engines' chart keys, which couples the planes.
	let _kluctlBlock = [if S.spec.kluctl != _|_ {S.spec.kluctl}, {}][0]

	let _chart = [if _kluctlBlock.helmChart != _|_ {_kluctlBlock.helmChart}, {}][0]

	// App-template apps take the GENERIC helm path, not #KluctlExtension.
	// The extension unifies `cluster: schema.#Cluster` (the full cluster
	// schema) once per app, which is the AD-034 O(N²) memory blow: even the
	// 3-app standalone demo OOMs (rc=137) during the kluctl export. The
	// generic fallback below emits helmChart + context (the app's values) +
	// the pvc overlay for storage, which is exactly what the kluctl jinja
	// adapter (helm-chart.yml / helm-values.yml / overlays/pvc.yaml)
	// consumes — including for app-template charts.
	//
	// if _isAppTemplate {
	// 	app_template.#KluctlExtension
	// }

	// Generic fallback parameters for every application.
	{
		output: {
			if _chart.chartName != _|_ {
				// `skipPrePull` must leave this plane as a real value. In
				// #HelmChartSpec it is an OPTIONAL field with a default
				// (`skipPrePull?: bool | *true`), and an optional field's
				// default never survives `cue export`. kluctl then reads the
				// absent key as false, demands a chart pre-pulled into a
				// project-local `.helm-charts/` directory (which only
				// `kluctl helm-pull` creates, and this generated project never
				// has one) and fails with "can't determine pulled chart dir.
				// No base dir for charts found". Non-optional here: the
				// default materialises, and an app that really wants the
				// pre-pull path still wins with an explicit false.
				helmChart: _chart & {skipPrePull: *true | bool}
			}
			if S.spec.storage != _|_ {
				volumes: {
					for k, v in S.spec.storage {
						"\(k)": {
							enabled: true
							type:    "persistentVolumeClaim"
							global:  "\(S.spec.appName)-\(k)"
						}
					}
				}
				overlays: pvc: [
					for k, v in S.spec.storage {
						name:         "\(S.spec.appName)-\(k)"
						size:         v.size
						storageClass: v.class
					}
				]
			}
			context: [
				if S.spec.values != _|_ {S.spec.values},
				{},
			][0]
			...
		}
	}
}
