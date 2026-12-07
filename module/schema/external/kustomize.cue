// vim: set ts=2 sw=2 et :
package external

import kz "github.com/epcim/mxc/schema/external/kustomize/v1beta1"

// #Kustomization is the upstream Kustomize document plus one MXC extension.
//
// The schema is generated, not hand-written: SchemaStore's kustomization.json
// at a pinned commit (see mxc/schema/catalog.cue). It lives in the versioned package
// external/kustomize/v1beta1 and must not be edited here.
//
// The only addition is `overlays`, which is not a Kustomize field. It is the
// MXC way to carry auxiliary manifests next to the chart: Kluctl writes them to
// a file and lists it under `resources`, and the Flux adapter appends them to
// the rendered output. Both engines read the same key.
#Kustomization: close({
	kz.#KustomizationUpstream

	overlays?: [...]
})
