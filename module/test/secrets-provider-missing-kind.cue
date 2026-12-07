package test

import "github.com/epcim/mxc/schema/mxc"

// Expected to fail vet: the legacy contract reserves `kind`. A binding that
// carries `kind` must be a typed provider schema; here no provider schema
// matches (`password` is not a provider field and the kubernetes source is
// missing), so every disjunct of #SecretsSpec fails: the provider schemas
// reject the shape, and the legacy contract rejects the `kind` field itself.
legacyWithKind: mxc.#SecretsSpec & {
	creds: {
		kind:     "kubernetes"
		password: "must-not-be-legacy"
	}
}
