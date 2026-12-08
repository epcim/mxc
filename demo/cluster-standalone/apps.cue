// Schema: [app.cue](../../module/schema/mxc/app.cue) -> mxc.#App
// cue-language-server: $schema=../../docs/generated-schema/mxc-cluster.schema.json
// vim: set ts=2 sw=2 et :
package mxc

import "github.com/epcim/mxc/schema/mxc:mxc"

cluster: apps: {
	// Infrastructure namespace applications
	infra: {
		traefik: mxc.#App & {
			appName:       "traefik"
			contextSchema: "#app-template" // Triggers app-template adapter behavior
			kluctl: helmChart: {
				repo:         "https://traefik.github.io/charts"
				chartName:    "traefik"
				chartVersion: "34.2.0"
				releaseName:  "traefik"
				namespace:    "sys"
			}
			ports: {
				web: port:       80
				websecure: port: 443
			}
			kustomize: {
				namespace: "sys"
			}
		}
	}

	// Home category applications
	home: {
		homarr: mxc.#App & {
			appName:       "homarr"
			contextSchema: "#app-template"
			kluctl: helmChart: {
				repo:         "https://bjw-s-labs.github.io/helm-charts"
				chartName:    "app-template"
				chartVersion: "4.6.2"
				releaseName:  "homarr"
				namespace:    "home"
			}
			image: {
				repository: "ghcr.io/ajnart/homarr"
				tag:        "0.16.1"
			}
			ports: {
				http: port: 7575
			}
			expose: {
				http: {
					target: "ingress"
					fqdn:   "homarr.\(cluster.network.domain)"
				}
			}
			kustomize: {
				namespace: "home"
			}
		}
	}

	// Media category applications
	media: {
		silo: mxc.#App & {
			appName:       "silo"
			contextSchema: "#app-template"
			kluctl: helmChart: {
				repo:         "https://bjw-s-labs.github.io/helm-charts"
				chartName:    "app-template"
				chartVersion: "4.6.2"
				releaseName:  "silo"
				namespace:    "media"
			}
			image: {
				repository: "ghcr.io/silo-server/silo-server"
				tag:        "latest"
			}
			ports: {
				http: port: 8080
			}
			expose: {
				http: {
					target: "ingress"
					fqdn:   "silo.\(cluster.network.domain)"
				}
			}
			kustomize: {
				namespace: "media"
			}
			secrets: {
				secretKey: "{{ secrets.media.silo.secretKey }}"
				notifications: {
					host: "{{ secrets.infra.notifications.host }}"
					port: "{{ secrets.infra.notifications.port }}"
					user: "{{ secrets.infra.notifications.user }}"
					pass: "{{ secrets.infra.notifications.pass }}"
					addr: "{{ secrets.infra.notifications.addr }}"
				}
			}
			context: {
				controllers: main: containers: main: env: {
					SECRET_KEY: secrets.secretKey
					SMTP_HOST:  secrets.notifications.host
					SMTP_PORT:  secrets.notifications.port
					SMTP_USER:  secrets.notifications.user
					SMTP_PASS:  secrets.notifications.pass
					SMTP_FROM:  secrets.notifications.addr
				}
			}
		}
	}

	// timoni plane fixture (AD-041, PoC A 2026-12-08): renders
	// .mxc/timoni/apps/web.yaml — a bundle fragment; fragments unify into one
	// bundle via `timoni bundle vet -f .mxc/timoni/apps/*.yaml`. The module ref
	// is a placeholder — swap to file://… for local module development.
	timoni: {
		web: mxc.#App & {
			appName: "web"
			timoni: {
				module:  "oci://ghcr.io/epcim-modules/web"
				version: "1.2.3"
				values: {
					replicas: 2
					service:  port: 8080
					message:  "resolved-by-mxc-compile"
				}
			}
		}
	}
}
