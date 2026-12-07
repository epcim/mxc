// vim: set ts=2 sw=2 et :
package flux

import (
	"list"
	"github.com/epcim/mxc/schema/mxc"
)

// #Projection validation rules for the Flux 2.x adapter
#Projection: {
	cluster: mxc.#Cluster

	// 1. Enforce clusterName is defined and non-empty
	cluster: clusterName: !=""

	// 2. Validate that all mapped Flux workloads have DNS-compliant Kubernetes resource names
	for catKey, catApps in cluster.apps {
		for appKey, appSpec in catApps {
			let _adapterList = [
				if (appSpec.adapter & string) != _|_ {[appSpec.adapter]},
				if (appSpec.adapter & [...string]) != _|_ {appSpec.adapter},
				[],
			][0]
			if list.Contains(_adapterList, "flux") {
				cluster: apps: "\(catKey)": "\(appKey)": appName: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			}
		}
	}
}
