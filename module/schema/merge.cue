// vim: set ts=2 sw=2 et :
package schema

import "list"

// AD-031 R2: the defaults merge contract, implemented once.
//
// TWO hard rules keep this cheap (see the PoC-R measurements in
// docs/ARCH_DECISIONS.md):
//
//  1. Concrete data only. A value enters a merge only when a real block
//     declares it. Never build `x & {defaults: {}}`: that value is schema
//     shaped, and a comprehension over it walks every optional field of the
//     typed schema, once per app.
//  2. Data in, data out. A merge result is never unified back into #Defaults,
//     #Cluster, or #AppIdentity. Re-typing a comprehension result re-walks the schema
//     at every consumer.
//
// Semantics (AD-030):
//   - Nearest wins. The chain is ordered root -> leaf; the leaf is nearest.
//   - Per domain, per key, four written-out levels. CUE has no recursion, so
//     the depth is explicit. Deeper nesting replaces, it does not merge.
//   - Maps fill absent keys from the ancestor; a present key wins.
//   - Lists replace by default. A path listed in `appendPaths` concatenates
//     (ancestor first, leaf after).
//   - `remove: domain: [key, ...]` drops a key. CUE has no delete operator,
//     so the removal is a declared list.
//
// All levels are inline comprehensions on purpose. A nested definition that
// takes its input as a field of the same name resolves that name to its own
// declaration (the type), not to the unified value (AD-026 S7).

// #DefaultsListAppend is the list policy table (AD-031 R2).
//
// A list at one of these paths concatenates: ancestor entries first, the leaf
// entries after. Every other list replaces. Add a path here, never in an app
// file. `k8s.networkPolicies` is a map and merges natively, so it is absent.
#DefaultsListAppend: [
	"k8s.kustomize.patches",
	"k8s.kustomize.configMapGenerator",
	"k8s.kustomize.secretGenerator",
	"k8s.kustomize.overlays",
	"k8s.kustomize.generators",
	"k8s.kustomize.transformers",
	"k8s.kustomize.bases",
	"k8s.runtime.tolerations",
	"compose.extraHosts",
	"compose.envFile",
	"aws.subnetIds",
]

// #MergeDomain merges one domain across a nearest-first list of concrete
// domain values. `maps[0]` is nearest (leaf); the last entry is the root.
#MergeDomain: {
	// Nearest-first. Every entry is concrete data.
	maps: [...]

	// Domain name, used only to match the appendPaths entries.
	domain: string

	// Paths whose lists concatenate instead of replacing. An entry is
	// "<domain>.<key>" or deeper.
	appendPaths: *[] | [...string]

	let _dom = domain
	let _keys = [for m in maps for k, _ in m {k}]

	out: {for k in _keys {
		// Level 1: one key of the domain.
		let _v1 = [for m in maps if m[k] != _|_ {m[k]}]
		let _n1 = _v1[0]
		let _l1 = (_n1 & [...]) != _|_
		let _s1 = (_n1 & {...}) != _|_
		let _a1 = list.Contains(appendPaths, "\(_dom).\(k)")

		// Level 2: the sub-keys of a map-valued key.
		let _m2 = [for m in _v1 if (m & {...}) != _|_ {m}]
		let _k2 = [for m in _m2 for s, _ in m {s}]

		"\(k)": [
			if _l1 && _a1 && len(_v1) > 1 {list.Concat(list.Reverse(_v1))},
			if _l1 {_n1},
			if _s1 {{for s in _k2 {
				let _v2 = [for m in _m2 if m[s] != _|_ {m[s]}]
				let _n2 = _v2[0]
				let _l2 = (_n2 & [...]) != _|_
				let _g2 = (_n2 & {...}) != _|_
				let _a2 = list.Contains(appendPaths, "\(_dom).\(k).\(s)")

				// Level 3: one sub-key. A map continues one level; a list
				// follows the policy at the full path.
				let _m3 = [for m in _v2 if (m & {...}) != _|_ {m}]
				let _k3 = [for m in _m3 for t, _ in m {t}]

				"\(s)": [
					if _l2 && _a2 && len(_v2) > 1 {list.Concat(list.Reverse(_v2))},
					if _l2 {_n2},
					if _g2 {{for t in _k3 {
						let _v3 = [for m in _m3 if m[t] != _|_ {m[t]}]
						let _n3 = _v3[0]
						let _l3 = (_n3 & [...]) != _|_
						let _a3 = list.Contains(appendPaths, "\(_dom).\(k).\(s).\(t)")

						// Level 4: the last merged level.
						let _m4 = [for m in _v3 if (m & {...}) != _|_ {m}]
						let _k4 = [for m in _m4 for u, _ in m {u}]

						"\(t)": [
							if _l3 && _a3 && len(_v3) > 1 {list.Concat(list.Reverse(_v3))},
							if _l3 {_n3},
							if (_n3 & {...}) != _|_ {{for u in _k4 {
								let _v4 = [for m in _m4 if m[u] != _|_ {m[u]}]
								let _n4 = _v4[0]
								let _l4 = (_n4 & [...]) != _|_
								let _a4 = list.Contains(appendPaths, "\(_dom).\(k).\(s).\(t).\(u)")
								"\(u)": [
									if _l4 && _a4 && len(_v4) > 1 {list.Concat(list.Reverse(_v4))},
									_n4,
								][0]
							}}},
							_n3,
						][0]
					}}},
					_n2,
				][0]
			}}},
			_n1,
		][0]
	}}
}

// #FoldDefaults folds a root -> leaf chain of node defaults blocks.
// The chain holds concrete blocks only; the bind site includes an element
// only when a real location or cluster declares it.
#FoldDefaults: {
	chain: [...]
	appendPaths: *[] | [...string]

	// Pass the chain through a let. Inside the #MergeDomain unification below
	// a bare `chain` would resolve to #MergeDomain's own field.
	let _c = chain

	// Leaf-first index order, then the leaf-first list of chain members.
	let _rev = [for i, _ in _c {len(_c) - 1 - i}]
	let _maps = [for i in _rev {_c[i]}]
	let _domains = [for m in _maps for k, _ in m if k != "remove" {k}]

	// One concrete result. No consumer re-runs this comprehension.
	out: {for d in _domains {"\(d)":
		(#MergeDomain & {
			"maps": [for m in _maps if m[d] != _|_ {m[d]}]
			"domain":      d
			"appendPaths": appendPaths
		}).out
	}}
}

// #TakeDefaults merges an app's own defaults over the folded node defaults.
// `app` holds concrete data only.
//
// STATUS (2026-11-15): implemented and tested, NOT wired into the adapters.
// Feeding a folded (comprehension-derived) block through #TakeDefaults inside
// a per-app adapter costs 1-2 s per app and explodes to 40-90 s on a three
// element chain, because the evaluator re-walks the result at every consumer.
// The adapters keep the cheap native unification (per-key for maps, the app
// value wins for scalars). Revisit when the evaluator cost is solved; the
// contract below is the target semantics.
#TakeDefaults: {
	// Folded node defaults (concrete).
	node: _

	// The app's own defaults (concrete).
	app: _

	appendPaths: *[] | [...string]

	// domain -> [key, ...] to drop after the merge.
	let _remove = [if app.remove != _|_ {app.remove}, {}][0]
	let _appDomains = {for k, v in app if k != "remove" {"\(k)": v}}
	let _domains = [for m in [node, _appDomains] for k, _ in m {k}]

	out: {for d in _domains {"\(d)": {
		let _maps = [
			for m in [_appDomains, node] if m[d] != _|_ if len(m[d]) > 0 {m[d]},
		]
		let _merged = (#MergeDomain & {
			"maps":        _maps
			"domain":      d
			"appendPaths": appendPaths
		}).out
		let _drop = [if _remove[d] != _|_ {_remove[d]}, []][0]
		for k, v in _merged if !list.Contains(_drop, k) {"\(k)": v}
	}}}
}
