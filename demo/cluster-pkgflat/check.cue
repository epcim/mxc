// vim: set ts=2 sw=2 et :
package mxc

// Same assertions as `cluster-pkgsplit/check.cue`. Both layouts must produce
// the same composed node and the same rendered HelmRelease.
let _specs = {
	for k, app in adapters.flux.output.apps {
		"\(k)": [for m in app.manifests if m.kind == "HelmRelease" {m}][0].spec
	}
}

assert: {
	site:     cluster.network.site & "prague"
	domain:   cluster.network.domain & "homelab.lan"
	timezone: cluster.defaults.env.TZ & "Europe/Prague"
	dnsServer: cluster.network.dns.servers[0] & "192.168.1.1"

	categories: [for c, _ in cluster.apps {c}] & ["cicd", "home", "media"]

	woodpeckerFqdn: cluster.apps.cicd.woodpecker.expose.http.fqdn & "ci.homelab.lan"
	siloFqdn:       cluster.apps.media.silo.expose.http.fqdn & "silo.homelab.lan"

	siloStorageClass: cluster.apps.media.silo.overlays.pvc[0].storageClass & "local-path"

	woodpeckerReloader: cluster.apps.cicd.woodpecker.values.podAnnotations["reloader.stakater.com/auto"] & "true"

	woodpeckerRelease: _specs["cicd/woodpecker"].chart.spec.chart & "app-template"
	woodpeckerValues:  _specs["cicd/woodpecker"].values.ingress.http.hosts[0].host & "ci.homelab.lan"
}
