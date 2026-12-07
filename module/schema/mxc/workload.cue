// vim: set ts=2 sw=2 et :
package mxc

import (
	"github.com/epcim/mxc/schema/external"
	"github.com/epcim/mxc/schema/secrets"
	"github.com/epcim/mxc/schema/secrets/infisical"
	"github.com/epcim/mxc/schema/secrets/kubernetes"
	"github.com/epcim/mxc/schema/secrets/vault"
)

// #ImageSpec defines high-level container image coordinates and pull settings.
#ImageSpec: {
	repository:  string
	tag?:        string | *"latest"
	digest?:     string
	pullPolicy?: "Always" | "IfNotPresent" | "Never"
	pullSecrets?: [...string]
	...
}

// #PortsSpec maps service port names to network port definitions.
#PortsSpec: [string]: external.#PortSpec & {
	port: *8080 | int
	...
}

// #ExposeSpec defines ingress and external routing intents.
#ExposeSpec: [PortName=string]: {
	target:        "ingress" | "loadbalancer" | "internal" | "none" | *"none"
	ingressClass?: string // Automatically resolved by compiler if empty; the adapter supplies the "" default
	fqdn?:         string // Automatically resolved by compiler if empty
	annotations?: [string]: string
	...
}

// #StorageSpec defines persistent volume intent.
#StorageSpec: [string]: external.#VolumeSpec & {
	...
}

// The legacy provider-neutral contract lives in schema/secrets/contract.cue.
// It is NOT re-exported here: the jsonschema exporter has one global name
// table across packages, so a re-export with the same definition name
// collides with the original when both land in one exported closure (AD-035).
// Reference secrets.#SecretContract directly.

// #SecretsSpec accepts a map of named secret bindings. Each value selects one
// explicitly selected provider or the legacy provider-neutral contract. Bare
// string leaves stay valid for legacy stacks. Do not default this union: a
// default can capture empty or legacy contract values. Fixed provider `kind`
// fields prevent provider fallback.
#SecretsSpec: {
	[SecretName=string]: infisical.#Infisical | vault.#Vault | kubernetes.#Kubernetes | secrets.#SecretContract | string
}

// #WithSecrets defines the single app-level secret configuration field.
// #AppIdentity composes this facet; #AppContainer does not, because secrets belong to
// the app contract and also apply to non-container workloads.
// AD-034 rule 1: closed. Embedding it in #AppIdentity (not `&`) keeps the secrets
// field part of the app contract while the contract itself stays closed.
#WithSecrets: {
	secrets?: #SecretsSpec
}

// #FlavorTier names a sizing preset.
//
// This is the shared vocabulary for `#AppIdentity.flavor`. A stack defines the
// presets that it supports in its local `_flavor` map. An unknown tier fails
// `cue vet` at the `_flavor[S.flavor]` lookup, so a typo cannot pass silently.
//
// `staging` and `prod` are environment tiers. They let one stack serve a
// staging cluster and a production cluster with different cpu/memory limits.
#FlavorTier: "nano" | "small" | "medium" | "large" | "xlarge" | "staging" | "prod" | string

// #ResourcesSpec defines container compute resource constraints.
#ResourcesSpec: {
	flavor?: #FlavorTier
	limits?: {
		cpu?:    string
		memory?: string
		...
	}
	requests?: {
		cpu?:    string
		memory?: string
		...
	}
	...
}

// Standard resource sizing presets.
//
// The size tiers give a stable cpu/memory baseline. The environment tiers
// (`staging`, `prod`) reuse the small and medium baselines. A stack may
// override them in its own `_flavor` map when the chart needs other values.
#ResourcePresets: {
	"nano": {
		requests: {cpu: "100m", memory: "128Mi"}
		limits: {cpu: "200m", memory: "256Mi"}
	}
	"small": {
		requests: {cpu: "250m", memory: "256Mi"}
		limits: {cpu: "500m", memory: "512Mi"}
	}
	"medium": {
		requests: {cpu: "500m", memory: "512Mi"}
		limits: {cpu: "1", memory: "1Gi"}
	}
	"large": {
		requests: {cpu: "1", memory: "1Gi"}
		limits: {cpu: "2", memory: "2Gi"}
	}
	"xlarge": {
		requests: {cpu: "2", memory: "2Gi"}
		limits: {cpu: "4", memory: "4Gi"}
	}

	// Environment tier: staging reuses the small baseline.
	"staging": {
		requests: {cpu: "250m", memory: "256Mi"}
		limits: {cpu: "500m", memory: "512Mi"}
	}

	// Environment tier: prod reuses the medium baseline.
	"prod": {
		requests: {cpu: "500m", memory: "512Mi"}
		limits: {cpu: "1", memory: "1Gi"}
	}
}

// #AppContainer defines MXC container lifecycle, storage, expose, and runtime escape extensions.
#AppContainer: {
	image?:    #ImageSpec
	ports?:    #PortsSpec
	expose?:   #ExposeSpec
	storage?:  #StorageSpec
	defaults?: #DefaultsMxc

	// Dynamic kustomize context mappings matching full upstream schemas.
	// AD-030: kept upstream-shaped; no auto-bridge into defaults.
	kustomize?: external.#Kustomization

	// Escape hatch for Mirantis K0rdent service configurations.
	// AD-030: kept upstream-shaped; no auto-bridge into defaults.
	k0rdent?: {
		serviceSpec?: {
			[string]: _
		}
		template?: string
		values?: {
			[string]: _
		}
	}

	// Application-specific templates or custom overlays configuration
	overlays?: {
		[string]: _
	}
}
