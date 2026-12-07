// vim: set ts=2 sw=2 et :
//
// LOCATION / LEVEL package.
//
// This is the reclass-style "class": one small, importable unit of site data
// shared by every cluster in the site. It imports nothing. Several clusters can
// import it, so the site name, timezone, and DNS are written once.
//
// Rule: this package never imports a cluster. The dependency direction is
// location -> (nothing), cluster-data -> location, apps -> cluster-data,
// root -> apps. That direction is what keeps CUE imports acyclic.
package location

data: {
	site:         "prague"
	level:        "lab"
	timezone:     "Europe/Prague"
	domainSuffix: "homelab.lan"
	dns: servers: ["192.168.1.1"]
}
