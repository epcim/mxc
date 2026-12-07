// vim: set ts=2 sw=2 et :
package vault

import (
	"encoding/yaml"
	"github.com/epcim/mxc/adapters/secrets"
	secret_schema "github.com/epcim/mxc/schema/secrets/vault"
)

// #Projection emits the Vault SecretProviderClass and the CSI volume and
// read-only mount for the declared Deployment container.
#Projection: {
	appName:    string
	namespace?: string
	secret:     secret_schema.#Vault

	let _secret = secret & {
		vaultAddress:   *"" | string
		roleName:       *"" | string
		namePrefix:     *"" | string
		vaultNamespace: *"" | string
		audience:       *"" | string
	}

	// Derive the default workload from the owning app; an explicit binding
	// override wins. `_ns` is bound to a let first: an inline
	// `[if namespace != _|_ {namespace}, appName][0]` inside a default struct
	// does not see the instance namespace.
	let _ns = [if namespace != _|_ {namespace}, appName][0]
	let _defaultWorkload = {
		kind:      "Deployment"
		name:      appName
		namespace: _ns
		container: "main"
	}
	let _workload = (_secret & {workload: *_defaultWorkload | secret_schema.#Workload}).workload
	let _prefix = [if _secret.namePrefix != "" {_secret.namePrefix}, "mxc-secret-\(appName)"][0]
	let _resourceName = "\(_prefix)-secrets"
	let _volumeName = "\(_prefix)-volume"

	output: {
		resources: [{
			// HashiCorp's current CSI provider examples use v1alpha1.
			apiVersion: "secrets-store.csi.x-k8s.io/v1alpha1"
			kind:       "SecretProviderClass"
			metadata: {
				name:      _resourceName
				namespace: _workload.namespace
			}
			spec: {
				provider: "vault"
				parameters: {
					vaultAddress:       _secret.vaultAddress
					roleName:           _secret.roleName
					vaultAuthMountPath: _secret.vaultAuthMountPath
					if _secret.vaultNamespace != "" {
						vaultNamespace: _secret.vaultNamespace
					}
					if _secret.audience != "" {
						audience: _secret.audience
					}
					objects: yaml.Marshal([
						for _, field in _secret.fields {
							objectName: field.fileName
							secretPath: field.path
							secretKey:  field.key
						},
					])
				}
			}
		}]
		resourceFiles: []
		patches: [{
			target: {
				kind:      _workload.kind
				name:      _workload.name
				namespace: _workload.namespace
				container: _workload.container
			}
			patch: {
				apiVersion: "apps/v1"
				kind:       "Deployment"
				metadata: {
					name:      _workload.name
					namespace: _workload.namespace
				}
				spec: template: spec: {
					volumes: [{
						name: _volumeName
						csi: {
							driver:   "secrets-store.csi.k8s.io"
							readOnly: true
							volumeAttributes: secretProviderClass: _resourceName
						}
					}]
					containers: [{
						name: _workload.container
						volumeMounts: [{name: _volumeName, mountPath: _secret.mountPath, readOnly: true}]
					}]
				}
			}
		}]
	}

	// Check the output against the common adapter contract.
	output: secrets.#ProjectionOutput
}
