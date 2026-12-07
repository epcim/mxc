// vim: set ts=2 sw=2 et :
package kluctl

import (
	"github.com/epcim/mxc/schema/mxc"
)

// #Validation holds optional package-level validations for the Kluctl adapter.
// These are unified with the #Projection block to enforce SRE boundaries.
#Projection: {
	cluster: mxc.#Cluster

	// 1. Enforce clusterName is defined and non-empty
	cluster: clusterName: !=""

	// 2. Every projected workload becomes a Kubernetes object, so its name
	// must be a DNS label. The constraint sits on the projection OUTPUT, not
	// on `cluster.apps`: writing back into `cluster.apps` while iterating it
	// makes `cluster` a cyclic fixpoint (see schema/mxc/cluster.cue), and CUE
	// v0.17 then fails to resolve unrelated disjunctions in the same value —
	// a `kubernetes` secret binding was reported as "field not allowed" on
	// its own `kind`, once the category held more than two apps.
	apps: [AppKey=string]: appName: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
}
