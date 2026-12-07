// vim: set ts=2 sw=2 et :
package infisical

// Definition names carry the provider prefix. The jsonschema exporter
// keeps one global name table across packages, so `#Field` here and a
// `#Field` in another provider package would collide when both are in
// one exported closure (AD-035).

// #InfisicalField identifies one source value and its file name in the mounted volume.
#InfisicalField: {
	path:     string
	key:      string
	fileName: string
	...
}

// #InfisicalWorkload identifies the Deployment and exact container that gets the mount.
#InfisicalWorkload: {
	kind:      "Deployment"
	name:      string
	namespace: string
	container: string
	...
}

// #Infisical is an app-level Infisical binding. It contains references only.
// Two delivery modes, one binding:
//   secretPath present  → the adapter emits an InfisicalStaticSecret CR
//                          (operator path: K8s Secret for valuesFrom/secretKeyRef)
//   fields present      → the adapter emits a SecretProviderClass
//                          (CSI path: mounted files for apps that read files)
//   both present        → both artifacts; the app uses whichever it needs.
#Infisical: close({
	kind: "infisical"

	infisicalUrl: string
	identityId:   string
	projectId:    string
	envSlug:      string

	// Infisical CSI supports Kubernetes authentication.
	authMethod:          *"kubernetes" | "kubernetes"
	audience?:           string
	useDefaultAudience?: bool

	// Secret delivery (operator path): the Infisical folder to sync into
	// a Kubernetes Secret. When present, the adapter emits an
	// InfisicalStaticSecret CR. The path defaults to the §2 convention
	// ("/category/appKey") in the projection — set it explicitly only
	// when the folder deviates.
	secretPath?: string

	// Override the target Kubernetes Secret name. Defaults to
	// appName + "-secrets" in the projection. Set when the consuming
	// chart expects a specific name (e.g., valuesFrom in the
	// forgejo-runner chart).
	secretName?: string

	// Operator sync cadence (operator path): how often the
	// InfisicalStaticSecret CR re-syncs its folder into the target
	// Secret. Default matches the operator's own default; a cluster
	// shortens it (for example "5m") so a freshly seeded value
	// materialises within minutes instead of up to one hour.
	refreshInterval: *"1h" | string

	// File delivery (CSI path): one entry per file to mount.
	fields: [ContractPath=string]: #InfisicalField

	// Optional override. Defaults derive from the owning app:
	// Deployment <appName>, app namespace, container "main".
	workload?: #InfisicalWorkload
	mountPath: *"/run/secrets" | string

	// Use a different prefix when the workload already uses the default names.
	namePrefix?: string
})
