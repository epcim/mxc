// vim: set ts=2 sw=2 et :
package external

// Kluctl Helm Chart specification matching the kluctl schema/structure
#HelmChartSpec: {
	repo?:         string
	chartName?:    string
	chartVersion?: string
	releaseName?:  string
	namespace?:    string
	skipCRDs?:     bool | *false
	skipPrePull?:  bool | *true

	// Git-sourced chart (kluctl: `helmChart.git`, see
	// https://github.com/kluctl/kluctl docs/kluctl/deployments/helm.md#git).
	// For a chart that lives in a repository but is published to no Helm
	// registry and no OCI registry — the cognis case.
	//
	// Mutually exclusive with `repo`/`chartName`/`chartVersion` AT THE KLUCTL
	// LEVEL (kluctl errors with "chartName can't be specified when using git
	// repos", verified in pkg/helm/chart.go). MXC does not duplicate that
	// check: the CLIs own their validation, the model only types the shape.
	//
	// `ref` accepts the ERGONOMIC string form and the kluctl-native object:
	//   ref: "v0.25.1"                    -> normalized by the adapter to {tag}
	//   ref: "1f2e..." (40 hex)           -> {commit}
	//   ref: "main"                       -> {branch}
	//   ref: {tag: "v0.25.1"}             -> passed through untouched
	// The object form is the escape hatch when auto-classification would
	// guess wrong (a branch whose name looks like a version).
	git?: {
		url: string
		ref: string | {
			branch?: string
			tag?:    string
			commit?: string
			raw?:    string
		}
		// Chart location inside that repository (its directory, which must
		// contain Chart.yaml).
		subDir?: string
	}
}

// Kluctl Deployment Item specification matching the upstream schema
#KluctlDeploymentItem: {
	path?:    string
	include?: string
	tags?: [...string]
	barrier?: bool
	vars?: [...#KluctlVarsSpec]
}

// Kluctl Variables block specification
#KluctlVarsSpec: {
	file?: string
	values?: {
		[string]: _
	}
}

// Kluctl deployment.yml root specification
#KluctlDeployment: {
	vars?: [...#KluctlVarsSpec]
	deployments?: [...#KluctlDeploymentItem]
}
