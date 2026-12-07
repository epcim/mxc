// vim: set ts=2 sw=2 et :
package secrets

// #WorkloadTarget identifies the exact Kubernetes Deployment container that
// receives a secret volume mount.
#WorkloadTarget: {
	kind:      "Deployment"
	name:      string
	namespace: string
	container: string
	...
}

// #WorkloadPatch carries a strategic merge patch for one exact Deployment
// and its named container. Keep this as structured CUE data until Flux marshals
// it for the HelmRelease post-renderer.
#WorkloadPatch: {
	target: #WorkloadTarget
	// Stable target for the deployment-level patch. The named container in the
	// patch limits the changes to the workload container declared above.
	patch: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {
			name:      target.name
			namespace: target.namespace
		}
		spec: template: spec: {
			volumes: [...#Volume]
			containers: [{
				name: target.container
				volumeMounts: [...#VolumeMount]
			}]
		}
	}
	...
}

#Volume: {
	name: string
	csi?: {
		driver:   "secrets-store.csi.k8s.io"
		readOnly: true
		volumeAttributes: {
			secretProviderClass: string
			...
		}
		...
	}
	secret?: {
		secretName: string
		items?: [...{key: string, path: string, ...}]
		...
	}
	...
}

#VolumeMount: {
	name:      string
	mountPath: string
	readOnly:  true
	...
}

// #KubernetesResource is open so providers can emit native resource shapes.
#KubernetesResource: {
	apiVersion: string
	kind:       string
	metadata: {
		name: string
		...
	}
	...
}

// #ProjectionOutput is the common independent secret-adapter result contract.
#ProjectionOutput: {
	resources: [...#KubernetesResource]
	resourceFiles: [...string]
	patches: [...#WorkloadPatch]
}
