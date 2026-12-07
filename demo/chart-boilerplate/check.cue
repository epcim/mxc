// vim: set ts=2 sw=2 et :
package mxc

// The gate for this demo is `cue vet`. Every expectation below is a CUE value:
// `actual & expected` fails when the values differ, and selecting a missing
// field fails the vet. No exported YAML is parsed by shell tooling.

let _specs = {
	for k, app in adapters.flux.output.apps {
		"\(k)": [for m in app.manifests if m.kind == "HelmRelease" {m}][0].spec
	}
}

assert: {
	// Boilerplate reaches a native chart: release policy, chart namespace,
	// and the chart-agnostic values key.
	traefikInterval:   _specs["kube-system/traefik"].interval & "15m"
	traefikDrift:      _specs["kube-system/traefik"].driftDetection.mode & "enabled"
	traefikCreateNS:   _specs["kube-system/traefik"].install.createNamespace & true
	traefikCleanup:    _specs["kube-system/traefik"].upgrade.cleanupOnFail & true
	traefikPullPolicy: _specs["kube-system/traefik"].values.global.image.pullPolicy & "IfNotPresent"
	traefikReplicas:   _specs["kube-system/traefik"].values.deployment.replicas & 2
	traefikChart:      _specs["kube-system/traefik"].chart.spec.chart & "traefik"

	// Cross-app reference: the chart value reads the cluster ingress class.
	traefikIngressClass: _specs["kube-system/traefik"].values.providers.kubernetesIngress.ingressClass & "traefik"

	// Boilerplate reaches app-template too, and the app override wins.
	portalInterval:   _specs["home/portal"].interval & "5m" // boilerplate says 15m
	portalPullPolicy: _specs["home/portal"].values.global.image.pullPolicy & "IfNotPresent"
	portalChart:      _specs["home/portal"].chart.spec.chart & "app-template"

	// The endpoint table is the single source for both the value and the route.
	portalAuthURL: _specs["home/portal"].values.controllers.main.containers.main.env.AUTH_URL & "https://auth.boilerplate.lan"
	portalOtelURL: _specs["home/portal"].values.controllers.main.containers.main.env.OTEL_URL & "http://otel-collector.observability.svc.cluster.local:4317"
	portalHost:    _specs["home/portal"].values.ingress.http.hosts[0].host & "portal.boilerplate.lan"
}
