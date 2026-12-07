// vim: set ts=2 sw=2 et :
package dispatch

import (
	secret_adapters "github.com/epcim/mxc/adapters/secrets"
	infisical_adp "github.com/epcim/mxc/adapters/secrets/infisical"
	kubernetes_adp "github.com/epcim/mxc/adapters/secrets/kubernetes"
	vault_adp "github.com/epcim/mxc/adapters/secrets/vault"
	infisical "github.com/epcim/mxc/schema/secrets/infisical"
	kubernetes "github.com/epcim/mxc/schema/secrets/kubernetes"
	vault "github.com/epcim/mxc/schema/secrets/vault"
	secret_schema "github.com/epcim/mxc/schema/secrets"
)

// #Projection dispatches per binding over the secrets map. Each binding's
// schema carries the discriminator (kind). The dispatch does not care about
// field names; it iterates and unifies each value with its provider schema.
// Legacy contracts without a kind produce no resources.
//
// The map value union mirrors #SecretsSpec. There is deliberately NO open
// `{...}` escape branch: an open branch would make every binding an ambiguous
// disjunction and every kind guard below would fire. With this union each
// value resolves to exactly one branch — a provider schema, the legacy
// contract, or a bare string. The legacy contract's `kind` reservation
// (kind?: string & int) makes the provider guards evaluate to false for
// legacy values, so they never reach a provider projection.
//
// Import convention: the schema packages (infisical, vault, kubernetes) carry
// the #Infisical/#Vault/#Kubernetes definitions used in the union and the
// per-binding secret unification; the *_adp aliases are the adapters
// (#Projection). Do not collapse these imports — the adapters do not export
// the schema definitions.
//
// Evaluator invariants (verified on CUE v0.17.0 and v0.18.0-rc.4; see
// AD-026 findings):
//   - Never iterate with the bare `_` variable: `for _ in x {_.f}` reads the
//     blank identifier (wildcard), so `_.f` is bottom and the export fails
//     as "incomplete". Always use a named iteration variable.
//   - Never write `field: field` inside a projection literal: the value
//     resolves to the field being defined (self-name collision), so the
//     nested projection sees the bare type, not the concrete value. Bind the
//     value to a let first.
#Projection: {
	appName:    string
	namespace?: string
	secrets: {[string]: infisical.#Infisical | vault.#Vault | kubernetes.#Kubernetes | secret_schema.#SecretContract | string}

	let _appName = appName
	let _namespace = [if namespace != _|_ {namespace}, _appName][0]

	let _legacyOut = {resources: [], resourceFiles: [], patches: []}

	// Each binding yields a list of zero or more outputs (a binding that
	// matches no guard contributes nothing). No `[0]` indexing, no list.Concat:
	// empty inputs flatten to empty lists instead of failing.
	let _perBinding = [for _name, _secret in secrets {
		[for _out in [
			if (_secret & {kind: "infisical"}) != _|_ {
				(infisical_adp.#Projection & {
					appName:   _appName
					namespace: _namespace
					secret:    _secret & infisical.#Infisical
				}).output
			},
			if (_secret & {kind: "vault"}) != _|_ {
				(vault_adp.#Projection & {
					appName:   _appName
					namespace: _namespace
					secret:    _secret & vault.#Vault
				}).output
			},
			if (_secret & {kind: "kubernetes"}) != _|_ {
				(kubernetes_adp.#Projection & {
					appName: _appName
					secret:  _secret & kubernetes.#Kubernetes
				}).output
			},
			// Legacy: kind-less nested contract value — no resources.
			if (_secret & {kind?: _|_}) != _|_ {_legacyOut},
			// Legacy: bare string leaf — no resources.
			if (_secret & string) != _|_ {_legacyOut},
		] {_out}]
	}]

	output: secret_adapters.#ProjectionOutput & {
		resources: [for _p in _perBinding for _o in _p for _r in _o.resources {_r}]
		resourceFiles: [for _p in _perBinding for _o in _p for _f in _o.resourceFiles {_f}]
		patches: [for _p in _perBinding for _o in _p for _c in _o.patches {_c}]
	}
}
