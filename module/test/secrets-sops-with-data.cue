package test

import "github.com/epcim/mxc/schema/secrets/kubernetes"

// Expected to fail vet: SOPS mode accepts a file reference only. Secret data
// stays in the encrypted file and is not embedded in CUE input.
sopsWithData: kubernetes.#Kubernetes & {
	kind: "kubernetes"
	source: {
		kind: "sops"
		file: "secrets/demo.sops.yaml"
		data: password: "must-not-be-here"
	}
}
