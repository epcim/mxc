package test

import (
	"github.com/epcim/mxc/schema/secrets"
	"github.com/epcim/mxc/adapters/secrets/infisical"
	"github.com/epcim/mxc/adapters/secrets/kubernetes"
	"github.com/epcim/mxc/adapters/secrets/vault"
	mxc "github.com/epcim/mxc/schema/mxc"
	secrets_schema "github.com/epcim/mxc/schema/secrets/infisical"
	vault_schema "github.com/epcim/mxc/schema/secrets/vault"
	k8s_schema "github.com/epcim/mxc/schema/secrets/kubernetes"
)

// Fixtures
workload: {
	kind:      "Deployment"
	name:      "test-app"
	namespace: "default"
	container: "main"
}

// 1. Infisical Provider Test
testInfisical: {
	appName: "infisical-app"
	secret: secrets_schema.#Infisical & {
		infisicalUrl: "https://infisical.example.net"
		identityId:   "id-123"
		projectId:    "proj-456"
		envSlug:      "prod"
		authMethod:   "kubernetes"
		fields: {
			"db-pass": {path: "/db", key: "PASS", fileName: "password"}
		}
		workload:  workload
		mountPath: "/run/secrets"
	}
	proj: infisical.#Projection & {
		appName: "infisical-app"
		secret:  secret
	}
	// Assertions
	_assert_res:     proj.output.resources[0].kind == "SecretProviderClass"
	_assert_files:   len(proj.output.resourceFiles) == 0
	_assert_patches: len(proj.output.patches) == 1
}

// 2. Vault Provider Test
testVault: {
	appName: "vault-app"
	secret: vault_schema.#Vault & {
		vaultAddress:       "https://vault.example.net"
		roleName:           "app-role"
		vaultAuthMountPath: "kubernetes"
		fields: {
			"api-key": {path: "secret/data/api", key: "KEY", fileName: "key"}
		}
		workload:  workload
		mountPath: "/run/secrets"
	}
	proj: vault.#Projection & {
		appName: "vault-app"
		secret:  secret
	}
	// Assertions
	_assert_res:     proj.output.resources[0].kind == "SecretProviderClass"
	_assert_files:   len(proj.output.resourceFiles) == 0
	_assert_patches: len(proj.output.patches) == 1
}

// 3. Kubernetes SOPS Provider Test
testK8sSops: {
	appName: "k8s-sops-app"
	secret: k8s_schema.#Kubernetes & {
		kind: "kubernetes"
		source: {
			kind: "sops"
			file: "secrets/app-secret.enc.yaml"
		}
	}
	proj: kubernetes.#Projection & {
		appName: "k8s-sops-app"
		secret:  secret
	}
	// Assertions
	_assert_res:     len(proj.output.resources) == 0
	_assert_files:   proj.output.resourceFiles[0] == "secrets/app-secret.enc.yaml"
	_assert_patches: len(proj.output.patches) == 0
}

// 4. Kubernetes Existing Provider Test
testK8sExisting: {
	appName: "k8s-existing-app"
	secret: k8s_schema.#Kubernetes & {
		kind: "kubernetes"
		source: {
			kind: "existing"
			name: "app-secret-existing"
		}
	}
	proj: kubernetes.#Projection & {
		appName: "k8s-existing-app"
		secret:  secret
	}
	// Assertions — existing mode is a pure declaration; emits nothing.
	_assert_res:     len(proj.output.resources) == 0
	_assert_files:   len(proj.output.resourceFiles) == 0
	_assert_patches: len(proj.output.patches) == 0
}

// 5. Legacy Contract Test
testLegacy: {
	secret: secrets.#SecretContract & {
		admin: {
			password: "plain-text-ref"
		}
	}
	// Since the legacy contract isn't processed by a provider projection 
	// yet in this proof-of-concept, we just verify it's a valid #SecretsSpec
	_spec: mxc.#SecretsSpec & secret
}

// 6. No Secret App Test
testNoSecret: {
	// Secret is omitted - valid optional field
}

testAppSecretOwnership: {
	base: mxc.#AppIdentity & {appName: "base", secrets: token: "legacy-ref"}
	container: mxc.#App & {appName: "container", secrets: token: "legacy-ref"}
}
