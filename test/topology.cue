package test

import (
	schema "github.com/epcim/mxc/schema"
	"github.com/epcim/mxc/schema/mxc"
)

_kafkaSpec: mxc.#App & {
	appName: "kafka"
	ports: {}
	expose: {}
}

topologyFixture: mxc.#Topology & {
	apiVersion: "topology.mxc.cue/v1alpha1"
	kind:       "Topology"
	name:       "global-infra"
	defaults: {
		env: {
			GLOBAL_VAR: "true"
		}
	}
	location: {
		cloud: {
			name: "cloud-providers"
			location: {
				"aws-us-east-2": {
					name: "aws-region-ohio"
					cluster: {
						gc01: {
							clusterName: "gc01"
							environment: "production"
							network: {
								domain: "ohio.aws.apealive.net"
								vips: {}
							}
							apps: {
								data: {
									"kafka-01": _kafkaSpec & {
										appName: "kafka"
									}
								}
							}
						}
					}
				}
			}
		}
		edge: {
			name: "edge-sites"
			location: {
				"site-prague": {
					cluster: {
						edge01: {
							clusterName: "edge01"
							environment: "production"
							network: {
								domain: "edge01.prg.apealive.net"
								vips: {}
							}
							apps: {
								iot: {
									esphome: mxc.#AppIdentity & {
										appName: "esphome"
									}
								}
							}
						}
					}
				}
			}
		}
	}
}

adapterIdentityFixture: {
	simple: schema.#BaseAppAdapter & {
		spec:    _kafkaSpec
		cluster: topologyFixture.location.cloud.location["aws-us-east-2"].cluster.gc01
	}
	customized: schema.#BaseAppAdapter & {
		name:         "kafka-custom"
		instanceName: "kafka-shard-0"
		spec:         _kafkaSpec
		cluster:      topologyFixture.location.cloud.location["aws-us-east-2"].cluster.gc01
	}
}
