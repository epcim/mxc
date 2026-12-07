// vim: set ts=2 sw=2 et :
package mxc

// #KubeSpec defines Kubernetes platform and cluster runtime configurations.
// It is the typed shape behind the vars-k8s editor schema export. #Cluster
// does not carry a `kube` field: runtime facts live in `defaults.k8s`
// (runtimes.#K8s).
#KubeSpec: {
	// Kubernetes distribution type
	type: "microk8s" | "k3s" | "talos" | "eks" | "gke" | "aks" | "kind" | "kwok" | string
	storage?: {
		default:      string
		performance?: string
		backup?:      string
		local?:       string
		...
	}
	ingress?: {
		// Default ingress class. A cluster that runs another controller states
		// it explicitly; an app-level `expose.*.ingressClass` still wins.
		class: *"traefik" | string
		annotations?: [string]: string
		...
	}
	namespaces?: [...string]
	env?: {
		TZ?: string
		...
	}
	...
}

// #Network is the NetBox-compatible network and IPAM topology value shape
// (AD-042). #Cluster carries it as the optional `network` field.
#Network: {
	site?:     string
	location?: string
	vlans?: [string]: #vlan
	dns?: {
		servers?: [...string]
		search?: [...string]
		...
	}
	lb_pools?: [string]: #lb_pool
	vips: [string]:      #vip
	domain: string
	...
}

#lb_pool: {
	vlan?: string
	// IP range (e.g., 172.31.2.32-172.31.2.63)
	range!: string
	interfaces?: [...string]
	...
}

#vip: {
	address!: string
	pool?:    string
	// DNS hostname
	dns?: string
	...
}

#vlan: {
	// VLAN ID (0 = untagged/native)
	id!:      int & >=0 & <=4094
	subnet!:  =~"^[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+/[0-9]+$"
	gateway?: string
	...
}

// ---------------------------------------------------------------------
// Cluster model, moved here from module/schema/cluster.cue. This package
// is the foundation: it does not import the base `schema` package.
// ---------------------------------------------------------------------

// #Cluster is the unified cluster contract (AD-042). Network and apps are
// FACETS of the same type, not separate types joined with `&`: the facets stay
// optional, so app-less fixtures, demos, and library packages keep compiling.
#Cluster: {
	clusterName: *"" | string
	environment: *"development" | "production" | "staging" | string
	domain?:     string

	// Node-level defaults (AD-030), symmetrical with #AppIdentity.defaults and #Location.defaults
	defaults?: #Defaults

	env?: [string]: string
	values?: {
		[string]: _
	}
	context?: {
		[string]: _
	}
	if context != _|_ {
		values: context
	}

	// IPAM and DNS topology, when the target has one.
	network?: #Network

	// Application workload inventory, grouped by category.
	apps?: {[Category=string]: {[AppKey=string]: #App}}
	...
}

// Deprecated stub: the defaults block is embedded directly in #Cluster (AD-030).
//#WithPlatform: {
//	defaults?: #Defaults
//	...
//}
