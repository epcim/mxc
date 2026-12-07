// vim: set ts=2 sw=2 et :
package vault

// Definition names carry the provider prefix. The jsonschema exporter
// keeps one global name table across packages, so `#Field` here and a
// `#Field` in another provider package would collide when both are in
// one exported closure (AD-035).

// #VaultField identifies one source value and its file name in the mounted volume.
#VaultField: {
	path:     string
	key:      string
	fileName: string
	...
}

// #VaultWorkload identifies the Deployment and exact container that gets the mount.
#VaultWorkload: {
	kind:      "Deployment"
	name:      string
	namespace: string
	container: string
	...
}

// #Vault is an app-level Vault CSI binding. It contains references only.
// Its fields match the official Vault Secrets Store CSI provider parameters.
#Vault: close({
	kind: "vault"

	vaultAddress:       string
	roleName:           string
	vaultAuthMountPath: *"kubernetes" | string
	vaultNamespace?:    string
	audience?:          string

	fields: [ContractPath=string]: #VaultField
	// Optional override. Defaults derive from the owning app.
	workload?: #VaultWorkload
	mountPath: *"/run/secrets" | string

	// Use a different prefix when the workload already uses the default names.
	namePrefix?: string
})
