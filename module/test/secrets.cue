package test

import (
	"github.com/epcim/mxc/schema/mxc"
	secret_k8s "github.com/epcim/mxc/schema/secrets/kubernetes"
	secret_infisical "github.com/epcim/mxc/schema/secrets/infisical"
	secret_vault "github.com/epcim/mxc/schema/secrets/vault"
	adp_infisical "github.com/epcim/mxc/adapters/secrets/infisical"
	adp_kubernetes "github.com/epcim/mxc/adapters/secrets/kubernetes"
	adp_vault "github.com/epcim/mxc/adapters/secrets/vault"
	adp_secret_dispatch "github.com/epcim/mxc/adapters/secrets/dispatch"
	adp_flux "github.com/epcim/mxc/adapters/flux"
)

// ---------------------------------------------------------------------------
// Fixtures. `secrets` is a map of NAMED bindings (#SecretsSpec); each binding
// value selects exactly one provider schema or stays a legacy leaf.
// ---------------------------------------------------------------------------

legacyBaseApp: mxc.#AppIdentity & {
	appName: "legacy-app"
	secrets: {
		api_key: "{{ secrets.app.api_key }}"
		database: password: "{{ secrets.app.database.password }}"
	}
}

legacyContainerApp: mxc.#App & {
	appName: "legacy-container"
	secrets: token: "{{ secrets.app.token }}"
}

infisicalBinding: mxc.#AppIdentity & {
	appName: "infisical-app"
	secrets: token: secret_infisical.#Infisical & {
		infisicalUrl: "https://infisical.example.invalid"
		identityId:   "identity-ref"
		projectId:    "project-ref"
		envSlug:      "production"
		fields: token: {path: "/app", key: "TOKEN", fileName: "token"}
		workload: {kind: "Deployment", name: "demo", namespace: "apps", container: "main"}
	}
}

vaultBinding: mxc.#AppIdentity & {
	appName: "vault-app"
	secrets: password: secret_vault.#Vault & {
		vaultAddress: "https://vault.example.invalid"
		roleName:     "app-role"
		fields: password: {path: "secret/data/app", key: "password", fileName: "password"}
		workload: {kind: "Deployment", name: "demo", namespace: "apps", container: "main"}
	}
}

sopsBinding: mxc.#AppIdentity & {
	appName: "sops-app"
	secrets: creds: secret_k8s.#Kubernetes & {
		source: {kind: "sops", file: "secrets/demo.sops.yaml"}
	}
}

// Existing mode is a pure declaration (#ExistingSource: kind + name only);
// it emits nothing — chart or deployment values do the referencing.
existingBinding: mxc.#AppIdentity & {
	appName: "existing-app"
	secrets: creds: secret_k8s.#Kubernetes & {
		source: {kind: "existing", name: "demo-credentials"}
	}
}

// ---------------------------------------------------------------------------
// Standalone provider and dispatch projections.
// ---------------------------------------------------------------------------

infisicalProjection: (adp_infisical.#Projection & {
	appName: "demo"
	secret:  infisicalBinding.secrets.token
}).output

vaultProjection: (adp_vault.#Projection & {
	appName: "demo"
	secret:  vaultBinding.secrets.password
}).output

sopsProjection: (adp_kubernetes.#Projection & {
	appName: "demo"
	secret:  sopsBinding.secrets.creds
}).output

existingProjection: (adp_kubernetes.#Projection & {
	appName: "demo"
	secret:  existingBinding.secrets.creds
}).output

// Dispatch over a kubernetes binding: the sops file must arrive through the
// kind-selected kubernetes adapter, proving discriminator-based dispatch.
sopsDispatchProjection: (adp_secret_dispatch.#Projection & {
	appName: "demo"
	secrets: creds: sopsBinding.secrets.creds
}).output

// Dispatch over an existing binding: emits nothing (pure declaration).
existingDispatchProjection: (adp_secret_dispatch.#Projection & {
	appName: "demo"
	secrets: creds: existingBinding.secrets.creds
}).output

// Dispatch over an infisical binding: full SecretProviderClass + CSI patch.
infisicalDispatchProjection: (adp_secret_dispatch.#Projection & {
	appName: "demo"
	secrets: token: infisicalBinding.secrets.token
}).output

mixedProviderCluster: mxc.#Cluster & {
	clusterName: "mixed-secrets"
	network: {
		domain: "example.invalid"
		vips: {}
	}
	apps: {
		infra: {
			"infisical-app": infisicalBinding
			"vault-app":     vaultBinding
			"sops-app":      sopsBinding
			"existing-app":  existingBinding
		}
	}
}

// ---------------------------------------------------------------------------
// Flux #AppAdapter compositions (dispatch called from the nested adapter
// definition — the former AD-025 blocker path).
// ---------------------------------------------------------------------------

fluxExistingOutput: (adp_flux.#AppAdapter & {
	cluster: mixedProviderCluster
	spec: mxc.#App & {
		appName: "demo"
		flux: helmChart: {
			repo:         "https://charts.example.invalid"
			chartName:    "demo"
			chartVersion: "1.0.0"
			releaseName:  "demo"
			namespace:    "apps"
		}
		kustomize: {
			namespace: "apps"
			patches: [{
				patch: "metadata:\n  labels:\n    existing: kept"
				target: {kind: "Deployment", name: "demo", version: "v1"}
			}]
		}
		secrets: existingBinding.secrets
	}
}).output

fluxSopsOutput: (adp_flux.#AppAdapter & {
	cluster: mixedProviderCluster
	spec: mxc.#App & {
		appName: "demo"
		flux: helmChart: {
			repo:         "https://charts.example.invalid"
			chartName:    "demo"
			chartVersion: "1.0.0"
			releaseName:  "demo"
			namespace:    "apps"
		}
		kustomize: {resources: ["secrets/demo.sops.yaml"]}
		secrets: sopsBinding.secrets
	}
}).output

fluxInfisicalOutput: (adp_flux.#AppAdapter & {
	cluster: mixedProviderCluster
	spec: mxc.#App & {
		appName: "demo"
		flux: helmChart: {
			repo:         "https://charts.example.invalid"
			chartName:    "demo"
			chartVersion: "1.0.0"
			releaseName:  "demo"
			namespace:    "apps"
		}
		secrets: infisicalBinding.secrets
	}
}).output

fluxNoSecretOutput: (adp_flux.#AppAdapter & {
	cluster: mixedProviderCluster
	spec: mxc.#App & {
		appName: "plain-app"
		flux: helmChart: {
			repo:         "https://charts.example.invalid"
			chartName:    "plain"
			chartVersion: "1.0.0"
			releaseName:  "plain-app"
			namespace:    "apps"
		}
	}
}).output

fluxLegacyOutput: (adp_flux.#AppAdapter & {
	cluster: mixedProviderCluster
	spec: mxc.#App & {
		appName: "legacy-app"
		flux: helmChart: {
			repo:         "https://charts.example.invalid"
			chartName:    "legacy"
			chartVersion: "1.0.0"
			releaseName:  "legacy-app"
			namespace:    "apps"
		}
		secrets: legacyBaseApp.secrets
	}
}).output

// ---------------------------------------------------------------------------
// Checks.
// ---------------------------------------------------------------------------

checks: {
	secretOwnership: {
		baseAppLegacyContract:       legacyBaseApp.secrets.api_key == "{{ secrets.app.api_key }}"
		containerAppLegacyContract:  legacyContainerApp.secrets.token == "{{ secrets.app.token }}"
		baseAppProviderBinding:      infisicalBinding.secrets.token.kind == "infisical"
		containerAppProviderBinding: existingBinding.secrets.creds.kind == "kubernetes"
	}
	infisical: {
		resources:     len(infisicalProjection.resources) == 1
		provider:      infisicalProjection.resources[0].spec.provider == "infisical"
		namespace:     infisicalProjection.resources[0].metadata.namespace == "apps"
		patches:       len(infisicalProjection.patches) == 1
		resourceFiles: len(infisicalProjection.resourceFiles) == 0
		container:     infisicalProjection.patches[0].patch.spec.template.spec.containers[0].name == "main"
	}
	vault: {
		resources: len(vaultProjection.resources) == 1
		provider:  vaultProjection.resources[0].spec.provider == "vault"
		patches:   len(vaultProjection.patches) == 1
		csi:       vaultProjection.patches[0].patch.spec.template.spec.volumes[0].csi.driver == "secrets-store.csi.k8s.io"
	}
	sops: {
		resources: len(sopsProjection.resources) == 0
		files:     sopsProjection.resourceFiles[0] == "secrets/demo.sops.yaml"
		patches:   len(sopsProjection.patches) == 0
	}
	existing: {
		resources: len(existingProjection.resources) == 0
		files:     len(existingProjection.resourceFiles) == 0
		patches:   len(existingProjection.patches) == 0
	}
	dispatch: {
		sopsFiles:      sopsDispatchProjection.resourceFiles[0] == "secrets/demo.sops.yaml"
		sopsNoPatches:  len(sopsDispatchProjection.patches) == 0
		existingEmpty:  len(existingDispatchProjection.resources) == 0 && len(existingDispatchProjection.resourceFiles) == 0 && len(existingDispatchProjection.patches) == 0
		infisicalOne:   len(infisicalDispatchProjection.resources) == 1
		infisicalName:  infisicalDispatchProjection.resources[0].metadata.name == "mxc-secret-demo-secrets"
		infisicalPatch: infisicalDispatchProjection.patches[0].patch.spec.template.spec.volumes[0].csi.volumeAttributes.secretProviderClass == "mxc-secret-demo-secrets"
	}
	flux: {
		existingPatches:    len(fluxExistingOutput.patches) == 1
		existingPatch:      fluxExistingOutput.manifests[2].spec.postRenderers[0].kustomize.patches[0].patch == "metadata:\n  labels:\n    existing: kept"
		existingNoFiles:    len(fluxExistingOutput.resourceFiles) == 0
		sopsFile:           fluxSopsOutput.resourceFiles[0] == "secrets/demo.sops.yaml"
		sopsPatches:        len(fluxSopsOutput.patches) == 0
		sopsManifestCount:  len(fluxSopsOutput.manifests) == 3
		noSecretFiles:      len(fluxNoSecretOutput.resourceFiles) == 0
		noSecretPatches:    len(fluxNoSecretOutput.patches) == 0
		legacyFiles:        len(fluxLegacyOutput.resourceFiles) == 0
		legacyPatches:      len(fluxLegacyOutput.patches) == 0
		infisicalPatches:   len(fluxInfisicalOutput.patches) == 1
		infisicalTarget:    fluxInfisicalOutput.manifests[2].spec.postRenderers[0].kustomize.patches[0].target.name == "demo"
		infisicalPatch:     fluxInfisicalOutput.manifests[2].spec.postRenderers[0].kustomize.patches[0].patch.spec.template.spec.volumes[0].csi.volumeAttributes.secretProviderClass == "mxc-secret-demo-secrets"
		infisicalManifests: len(fluxInfisicalOutput.manifests) == 4
		infisicalSpc:       fluxInfisicalOutput.manifests[3].kind == "SecretProviderClass"
	}
	mixedProvider: mixedProviderCluster.apps.infra["vault-app"].secrets.password.kind == "vault"
}
