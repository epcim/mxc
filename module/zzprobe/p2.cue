package probe

import "github.com/epcim/mxc/schema/mxc"

app: mxc.#App & {
	appName: "infisical"
	kluctl: helmChart: {repo: "https://x", chartName: "c", chartVersion: "1"}
	kustomize: {
		namespace: "infisical"
		labels: [{pairs: {app: "infisical"}}]
		patches: [{
			target: {kind: "Deployment", name: "infisical"}
			patch: "..."
		}]
	}
}
