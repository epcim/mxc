// vim: set ts=2 sw=2 et :
package secrets

// #SecretContract is the legacy provider-neutral app contract.
// String leaves name values; nested structs group fields by app purpose.
//
// It reserves only `kind`. A binding that carries `kind` must be a typed
// provider schema (infisical.#Infisical, kubernetes.#Kubernetes, ...), never
// a legacy map. The reservation is one field only, so the contract stays
// independent of how many provider schemas exist. Do NOT add per-provider
// reservation fields here: `_|_`-typed optional fields break CUE v0.17
// disjunction evaluation in the #SecretsSpec union ("empty disjunction").
#SecretContract: {
	kind?:    string & int
	[string]: string | #SecretContract
}
