// vim: set ts=2 sw=2 et :
package external

// Hand-written upstream-shaped types live in this package (kluctl, argocd,
// netbird, the K8s fragments) plus the one thin extension over a generated
// schema (kustomize.cue).
//
// The catalog and the fetch/conversion logic live outside the CUE module, in
// the schema tool directory at the repository root:
//
//     mxc/schema/          catalog.cue, justfile, fetched/, generated/
//
// Run it as `just schema::<verb>` (list, validate, fetch, convert, sync,
// status, clean). Generated CUE is copied by `just schema::sync` into a
// versioned package under this directory, never merged into it:
//
//     external/flux/v2/           #HelmReleaseSpec   (fluxcd/helm-controller)
//     external/kustomize/v1beta1/ #Kustomization     (SchemaStore)
//     external/catalog/           reserved mount point, empty today
//
// The package name equals the last path element, so the API version is visible
// at every import site. The generating release stays in the filename, for
// example helmrelease.v1.7.1.cue.
