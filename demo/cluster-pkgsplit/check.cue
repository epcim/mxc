// vim: set ts=2 sw=2 et :
package mxc

// The gate for this demo is `cue vet`. Each line below is an assertion:
// `actual & expected` fails when the two values differ.
//
// The point: the split layout must produce the SAME composed node and the SAME
// rendered HelmRelease as a flat package would. Package boundaries change the
// source layout, not the result.
let _specs = {
	for k, app in adapters.flux.output.apps {
		"\(k)": [for m in app.manifests if m.kind == "HelmRelease" {m}][0].spec
	}
}

assert: {
	// Location -> node inheritance.
	site:     cluster.network.site & "prague"
	domain:   cluster.network.domain & "homelab.lan"
	timezone: cluster.defaults.env.TZ & "Europe/Prague"
	dnsServer: cluster.network.dns.servers[0] & "192.168.1.1"

	// Root -> app wiring: all three categories are present.
	categories: [for c, _ in cluster.apps {c}] & ["cicd", "home", "media"]

	// Category package -> node data: the FQDN is derived, not copied.
	woodpeckerFqdn: cluster.apps.cicd.woodpecker.expose.http.fqdn & "ci.homelab.lan"
	siloFqdn:       cluster.apps.media.silo.expose.http.fqdn & "silo.homelab.lan"

	// Node defaults -> app overlay.
	siloStorageClass: cluster.apps.media.silo.overlays.pvc[0].storageClass & "local-path"

	// Cross-app policy from the composition root.
	woodpeckerReloader: cluster.apps.cicd.woodpecker.values.podAnnotations["reloader.stakater.com/auto"] & "true"

	// End to end: the Flux projection renders the same object as before.
	woodpeckerRelease: _specs["cicd/woodpecker"].chart.spec.chart & "app-template"
	woodpeckerValues:  _specs["cicd/woodpecker"].values.ingress.http.hosts[0].host & "ci.homelab.lan"
}
