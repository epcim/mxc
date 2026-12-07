package test

import (
	mxc "github.com/epcim/mxc/schema/mxc:mxc"
)

// Test 1: Ultra-minimal #AppIdentity (e.g. for native Helm charts)
testMinimalApp: mxc.#AppIdentity & {
	appName: "traefik-native"
	values: {
		additionalArguments: ["--api.insecure=true"]
	}
}

// Test 2: Standard Container #App
testContainerApp: mxc.#App & {
	appName: "web-portal"
	image: {
		repository: "nginx"
		tag:        "1.27"
		pullPolicy: "Always"
		pullSecrets: ["regcred"]
	}
	ports: http: port: 80
	expose: http: {
		target:       "ingress"
		ingressClass: "traefik"
	}
	storage: data: {
		size:  "10Gi"
		class: "longhorn"
	}
}

// Test 3: Composed Cluster Definition
testComposedCluster: mxc.#Cluster & {
	clusterName: "test-cluster"
	environment: "staging"
	defaults: k8s: {
		distribution: "talos"
		storage: defaultClass: "longhorn"
		ingress: class: "traefik"
	}
	network: {
		domain: "example.internal"
		vips: k8s_api: address: "10.0.0.1"
	}
	apps: infra: web: testContainerApp
}

// Test 4: Custom Extension on #App with open tails
testExtendedApp: mxc.#App & {
	appName: "ai-inference"
	image: repository: "vllm/vllm-openai"
	// Custom extended fields allowed by open struct tails
	gpu: {
		vendor: "nvidia"
		count:  2
	}
	customMonitoring: {
		metricsPath: "/metrics"
		scrape:      true
	}
}
