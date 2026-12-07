// vim: set ts=2 sw=2 et :
package mxc

import (
	"github.com/epcim/mxc/schema/mxc"
)

// The cluster. Only the values this demo needs; the point of the file is the
// endpoint table below it.
cluster: mxc.#Cluster & {
	clusterName: "chart-boilerplate-demo"
	environment: "development"
	defaults: k8s: ingress: class: "traefik"
	network: {
		domain: "boilerplate.lan"
		vips: {}
	}
}

// Endpoint table: one routable URL per counterpart, declared once and read by
// every workload that talks to it.
//
// This is the cheap form of a cross-app reference. Inside one package a plain
// field is enough; across packages the reading app imports the defining
// package (see mxc-library stacks that read `#Mimir.kustomize.namespace`).
// What matters is that the URL is written once, and that a change to the domain
// moves every consumer, including the values payload.
endpoints: {
	auth:   "https://auth.\(cluster.network.domain)"
	portal: "portal.\(cluster.network.domain)"
	otel:   "http://otel-collector.observability.svc.cluster.local:4317"
}
