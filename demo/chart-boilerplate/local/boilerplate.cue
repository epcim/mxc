// vim: set ts=2 sw=2 et :
package local

// #ChartBoilerplate is the boilerplate that this cluster repeats for every
// Helm chart workload.
//
// Three rules keep it honest:
//
//   - It stays in the cluster directory. MXC core and mxc-library do not learn
//     about "kube-system", "IfNotPresent", or this cluster's interval. Those
//     are this installation's choices.
//   - It is plain data unified with the app contract (`&`), not a new core
//     key. An app reads it exactly like a stack definition:
//
//         traefik: _local.#ChartBoilerplate & { ... }
//
//     The app wins per key, because the app writes the concrete value and the
//     boilerplate writes the same field.
//   - Every level is open (`...`). A definition is closed by default, so a
//     closed mixin would reject the app's own chart coordinates and container
//     keys as "field not allowed". The closed type is the app contract
//     (`#App`); the mixin only fills the boilerplate.
//
// The shape works for a native chart and for app-template. The keys that only
// one engine reads (`helmChart.skipCRDs`) are carried for that engine
// and ignored by the other, not duplicated.
#ChartBoilerplate: {
	// State the namespace once. Both engine blocks derive from it, so the
	// release and the rendered kustomization cannot disagree.
	kustomize: {
		namespace: string
		resources: ["helm-rendered.yaml"]
		labels: [{
			pairs: {
				"app.kubernetes.io/managed-by": "flux"
			}
		}]
		...
	}

	// One open `flux` block, not two `flux:` declarations: the engine block is
	// the app contract's (`#App` adds keys this mixin never names), so a closed
	// level here rejects them as "field not allowed".
	flux: {
		helmChart: {
			namespace: kustomize.namespace
			skipCRDs:  false
			...
		}

		// Flux policy for every release in this cluster. Per-key override: an app
		// that needs a shorter interval writes `flux: helmRelease: interval: "5m"`.
		helmRelease: {
			interval: *"15m" | string
			install: createNamespace: true
			upgrade: cleanupOnFail: true
			driftDetection: mode: *"enabled" | "warn" | "disabled"
			...
		}
		...
	}

	// Chart-agnostic values this cluster always sets. Chart-specific values
	// stay in the app; this block is only the part that would otherwise be
	// copied into every app.
	values: {
		global: image: pullPolicy: "IfNotPresent"
		...
	}
	...
}
