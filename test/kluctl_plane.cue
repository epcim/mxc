package test

import (
	"github.com/epcim/mxc/adapters/kluctl"
	"github.com/epcim/mxc/schema/mxc"
)

// Kluctl plane fixture: one charted app, one charted app that demands the
// pre-pull path, and one chartless app. The gate asserts the projected values
// the jinja templates (helm-chart.yml / helm-values.yml / kustomization.yml)
// consume, because a value missing here renders as a missing var in kluctl.
kluctlCluster: mxc.#Cluster & {
	clusterName: "kluctl-fixture"
	environment: "test"
	network: {
		domain: "kluctl.test"
		vips:   {}
	}
	apps: infra: {
		charted: mxc.#App & {
			appName: "charted"
			ports:   {}
			expose:  {}
			kluctl: helmChart: {
				repo:         "https://helm.cilium.io/"
				chartName:    "cilium"
				chartVersion: "1.20.5"
				releaseName:  "charted"
				namespace:    "kube-system"
			}
			kustomize: namespace: "kube-system"
			values: kubeProxyReplacement: true
		}
		prepulled: mxc.#App & {
			appName: "prepulled"
			ports:   {}
			expose:  {}
			kluctl: helmChart: {
				repo:         "https://helm.cilium.io/"
				chartName:    "cilium"
				chartVersion: "1.20.5"
				releaseName:  "prepulled"
				namespace:    "kube-system"
				skipPrePull:  false
			}
			kustomize: namespace: "kube-system"
		}
		chartless: mxc.#App & {
			appName: "chartless"
			ports:   {}
			expose:  {}
			kluctl: {}
			kustomize: {
				namespace: "kube-system"
				resources: ["overlays/pvc.yaml"]
			}
		}
	}
}

kluctlPlane: kluctl.#Bind & {
	cluster: kluctlCluster
}
