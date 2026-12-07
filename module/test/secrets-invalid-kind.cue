package test

import "github.com/epcim/mxc/schema/mxc"

// Expected to fail vet: an unsupported provider discriminator is not a legacy
// secret field and cannot select a different adapter. The binding is a struct
// entry of the #SecretsSpec map, so every disjunct must reject it: the
// provider schemas reject the unknown `kind`, and the legacy contract
// reserves `kind` (kind?: string & int).
invalidProviderKind: mxc.#SecretsSpec & {
	creds: {
		kind:  "unknown-provider"
		token: "reference"
	}
}
