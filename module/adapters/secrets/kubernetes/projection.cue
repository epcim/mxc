// vim: set ts=2 sw=2 et :
package kubernetes

import (
	"github.com/epcim/mxc/adapters/secrets"
	secret_schema "github.com/epcim/mxc/schema/secrets/kubernetes"
)

// #Projection passes the Secret reference to the deployer. The adapter does
// nothing else: chart or deployment values wire consumption.
// - SOPS mode:     resourceFiles = [file]; Flux decrypts and applies it.
// - Existing mode: emits nothing (pure declaration).
#Projection: {
	appName: string
	secret:  secret_schema.#Kubernetes

	let _resourceFiles = [
		if (secret.source & {kind: "sops"}) != _|_ {
			[(secret.source & secret_schema.#SopsSource & {file: *"" | string}).file]
		},
		[],
	][0]

	output: {
		resources: []
		resourceFiles: _resourceFiles
		patches: []
	}

	output: secrets.#ProjectionOutput
}
