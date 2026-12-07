// vim: set ts=2 sw=2 et :
package kubernetes

#SopsSource: close({
	kind: "sops"
	// Flux receives this exact path and handles decryption at runtime.
	// MXC never reads, decrypts, or rewrites this file.
	file: string
})

#ExistingSource: close({
	kind: "existing"
	// Declaration only: the in-cluster Secret this app depends on.
	// Emits nothing; chart values do the referencing.
	name: string
})

// #Kubernetes describes a Kubernetes Secret reference. It contains no Secret
// values. The adapter passes the reference; it never patches the workload.
// Chart or deployment values wire consumption (secretKeyRef, volumes, etc.).
#Kubernetes: close({
	kind:   "kubernetes"
	source: #SopsSource | #ExistingSource
})
