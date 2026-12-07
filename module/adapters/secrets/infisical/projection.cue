// vim: set ts=2 sw=2 et :
package infisical

import (
	"encoding/yaml"
	"github.com/epcim/mxc/adapters/secrets"
	secret_schema "github.com/epcim/mxc/schema/secrets/infisical"
)

// #Projection emits the Infisical SecretProviderClass and the CSI volume and
// read-only mount for the declared Deployment container.
#Projection: {
	appName:    string
	namespace?: string
	secret:     secret_schema.#Infisical

	let _secret = secret & {
		// Only optional fields need concrete defaults so downstream
		// `!= ""` comparisons don't hit _|_. Required fields (url,
		// identityId, projectId, envSlug) flow through from the schema
		// and #InfisicalSecretBase — no re-defaulting needed.
		namePrefix:         *"" | string
		secretName:         *"" | string
		audience:           *"" | string
		useDefaultAudience: *false | bool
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

	// Target Secret name for the operator path: secretName
	// override wins, appName + "-secrets" is the default.
	let _secretName = [
		if _secret.secretName != _|_ && _secret.secretName != "" {_secret.secretName},
		"\(appName)-secrets",
	][0]

	output: {
		// Operator path: when secretPath is present, emit an
		// InfisicalStaticSecret CR (syncs the folder into a K8s Secret).
		// The CR is the adapter's output, not per-app code. The target
		// Secret name: secretName override > appName + "-secrets".
		if _secret.secretPath != _|_ {
			resources: [{
				apiVersion: "secrets.infisical.com/v1beta1"
				kind:       "InfisicalStaticSecret"
				metadata: {
					name:      _secretName
					namespace: _ns
				}
				spec: {
					infisicalAuthRef: {
						// Points to the shared InfisicalAuth CR the
						// secrets-operator instance carries (apps-infra.cue).
						// Per-app identity: override in the binding's
						// cluster profile or future schema field.
						name:      "infisical"
						namespace: "infisical"
					}
					syncOptions: refreshInterval: _secret.refreshInterval
					sources: [{
						projectId:       _secret.projectId
						environmentSlug: _secret.envSlug
						secretPath:      _secret.secretPath
					}]
					targets: [{
						name:           _secretName
						namespace:      _ns
						kind:           "Secret"
						creationPolicy: "Owner"
					}]
				}
			}]
		}

		// CSI path: when fields are present, emit the SPC + volume patch.
		if len([for k, _ in _secret.fields {k}]) > 0 {
			resources: [{
				apiVersion: "secrets-store.csi.x-k8s.io/v1"
				kind:       "SecretProviderClass"
				metadata: {
					name:      _resourceName
					namespace: _workload.namespace
				}
				spec: {
					provider: "infisical"
					parameters: {
						infisicalUrl: _secret.infisicalUrl
						authMethod:   _secret.authMethod
						identityId:   _secret.identityId
						projectId:    _secret.projectId
						envSlug:      _secret.envSlug
						if _secret.audience != "" {
							audience: _secret.audience
						}
						if _secret.useDefaultAudience == true {
							useDefaultAudience: "true"
						}
						secrets: yaml.Marshal([
							for _, field in _secret.fields {
								secretPath: field.path
								fileName:   field.fileName
								secretKey:  field.key
							},
						])
					}
				}
			}]
		}
		resourceFiles: []
		// CSI volume patch: only when fields are present (the SPC mount).
		if len([for k, _ in _secret.fields {k}]) > 0 {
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

		// Operator-only (no fields): no volume patch, no SPC — just the CR.
		if len([for k, _ in _secret.fields {k}]) == 0 {
			patches: []
		}
	}

	// Check the output against the common adapter contract.
	output: secrets.#ProjectionOutput
}
