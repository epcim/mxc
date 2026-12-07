// vim: set ts=2 sw=2 et :
package mxc

import (
	fluxv2 "github.com/epcim/mxc/schema/external/flux/v2"
	"github.com/epcim/mxc/schema/mxc/runtimes"
)

// #DefaultsMxc is the default MXC-opinionated defaults profile with typed domain execution facets.
#DefaultsMxc: {
	// Standard runtime execution domains (optional and typed if used)
	k8s?:     runtimes.#K8s
	compose?: runtimes.#Compose
	aws?:     runtimes.#Aws
	k0rdent?: runtimes.#K0rdent

	// Generic multi-cloud or cross-domain IaC tool engine escape hatch
	terraform?: {
		backend?: string
		providers?: [...string]
		[string]: _
	}

	env?: {
		TZ?:      *"UTC" | string
		[string]: string
	}
	...
}

// #DefaultsMxcLab provides standard reference defaults for a Talos + Traefik homelab environment.
#DefaultsMxcLab: {
	env: {
		TZ:       *"Europe/Prague" | string
		[string]: string
	}
	k8s: runtimes.#K8s & {
		distribution: *"talos" | string
		storage: {
			defaultClass: *"local-path" | string
			classes: {
				fast:       "local-path"
				replicated: "longhorn"
				backup:     "nfs-backup"
			}
		}
		ingress: {
			provider: "traefik"
			class:    "traefik"
			annotations: {
				"traefik.ingress.kubernetes.io/router.entrypoints": "websecure"
				"traefik.ingress.kubernetes.io/router.tls":         "true"
			}
		}
		...
	}
	...
}

// ---------------------------------------------------------------------
// #Defaults, moved here from module/schema/defaults.cue. #DefaultsMxc and
// #DefaultsMxcLab above are the MXC profiles and are declared in this file.
// ---------------------------------------------------------------------

// #Defaults defines the node-level defaults block (AD-030).
// It is resource-free, with open outer seams (...) to support arbitrary domains.
// The block is symmetrical on #Cluster, #Location, and #AppIdentity.
#Defaults: {
	// Environment variables merged into every app in scope
	env?: [string]: string

	// Standard runtime domains (optional and typed if used)
	k8s?:     runtimes.#K8s
	compose?: runtimes.#Compose
	aws?:     runtimes.#Aws
	k0rdent?: runtimes.#K0rdent

	// Flux engine defaults: cluster-wide HelmRelease policy. The app's
	// `flux.helmRelease` block wins per key (AD-030 merge order).
	flux?: {
		helmRelease?: fluxv2.#HelmReleaseSpec
		...
	}

	...
}
