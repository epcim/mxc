// vim: set ts=2 sw=2 et :
package secrets

import (
	"github.com/epcim/mxc/schema/secrets/infisical"
	"github.com/epcim/mxc/schema/secrets/kubernetes"
	"github.com/epcim/mxc/schema/secrets/vault"
)

// This file is the single import point for the secret provider schemas.
// Cluster and app files MUST import this top-level package only:
//
//	import _secrets "github.com/epcim/mxc/schema/secrets"
//
// and reference _secrets.#Infisical, _secrets.#Kubernetes, _secrets.#Vault
// or _secrets.#SecretContract. The provider sub-packages
// (schema/secrets/infisical, .../kubernetes, .../vault) are module-internal;
// do not import them directly in cluster or app files (aliases such as _k8s
// are ambiguous). Each re-exported name matches its schema `kind` value.

// #Infisical is the Infisical CSI provider schema (kind "infisical").
#Infisical: infisical.#Infisical

// #Kubernetes is the Kubernetes Secret reference schema (kind "kubernetes").
#Kubernetes: kubernetes.#Kubernetes

// #Vault is the Vault CSI provider schema (kind "vault").
#Vault: vault.#Vault
