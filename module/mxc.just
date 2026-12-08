set quiet := true
# Pass recipe arguments to shebang scripts as real positional arguments. Some
# helpers read $argv directly; without this they would receive zero arguments.
set positional-arguments := true

# MXC_DIR is the base directory of this MXC setup (where mxc.just lives).
MXC_DIR := source_dir()
# GIT_ROOT is the real git repository root: env override, else the parent of
# the mxc checkout (module/ is one level below the checkout root). All global
# cluster operations resolve against GIT_ROOT.
GIT_ROOT := env_var_or_default("GIT_ROOT", MXC_DIR / "../..")
TARGET := env('MXC_TARGET', '')
# Lean, adapter-agnostic app index expression: a JSON list of
# {category, appKey, appName, namespace, flux, kluctl} for every apps entry.
# It is the ONE source of truth for addressing and plane membership: no recipe
# may inline its own copy (they drift, and a drifted copy misroutes commands).
# `\u0023app-template` keeps a literal '#' out of this file: just's lexer ends
# the string at it.
# A namespace is REQUIRED on every instance: it is the addressing unit
# (<namespace>/<appKey>), so this reads it directly and an instance without
# one fails the render instead of silently becoming unnamed. No adapter overlay
# is needed, and no per-app `adapter` value is read. Shared by _app-resolve
# and the mxc::export selector paths. The loop variable is
# `_appKey` on purpose: an output field named `appKey` self-references the
# field being defined (the label collision documented as AD-026 invariant S7).
APP_INDEX_EXPR := '[for catKey, catApps in cluster.apps for _appKey, a in catApps {category: catKey, appKey: _appKey, appName: (a & {appName: string}).appName, namespace: (a & {kustomize: {namespace: string}}).kustomize.namespace, flux: (a.flux != _|_), kluctl: (a.kluctl != _|_)}]'

# Plane and engine modules, all mounted under the mxc:: key. Each module file
# owns one scope; call its recipes directly (just mxc::flux::diff — no aliases):
#   mxc-fluxcd.just        mxc::flux::      Flux plane (diff, init, apply, release, status)
#   mxc-cue.just           mxc::cue::       CUE language (fmt, vet, render)
#   mxc-test.just          mxc::test::      MXC model test gates (all, topology, ...)
#   mxc-cue-packages.just  mxc::packages::  CUE module packages (sync, update, prune,
#                                           package, publish, ghcr-login, ghcr-status)
# The kluctl-era backup in mxc-kluctl.just stays unmounted; the live plane is
# mxc-kluctl-plane.just (generated project under .mxc/kluctl/).
mod? kluctl './mxc-kluctl-plane.just'
mod? flux './mxc-fluxcd.just'
mod? cue './mxc-cue.just'
mod? test './mxc-test.just'
mod? packages './mxc-cue-packages.just'
[private]
_module_dir := if path_exists(source_dir() + "/module/cue.mod") == "true" { source_dir() + "/module" } else if path_exists(source_dir() + "/schema") == "true" { source_dir() } else { MXC_DIR + "/module" }

# Resolve cluster path relative to repository root
[private]
[no-cd]
_resolve-cluster dest="":
    #!/usr/bin/env fish
    # Normalized repository root: GIT_ROOT can contain a "mxc/.." segment.
    set -l repo_root (realpath "{{ GIT_ROOT }}")
    if test -n "{{ dest }}"
        test -f "{{ GIT_ROOT }}/{{ dest }}/mxc.cue"; and echo "{{ dest }}"; and exit 0
    else
        test -f "mxc.cue"; and echo (string replace "$repo_root/" "" "$PWD"); and exit 0
    end
    echo "❌ Error: Cannot find cluster directory (missing mxc.cue)." >&2
    if test -n "{{ dest }}"
        echo "   Attempted dest: $repo_root/{{ dest }}" >&2
    end
    echo "   Select the cluster with -d/--dest <cluster> or the MXC_TARGET env var, or run the command from a cluster directory." >&2
    exit 1

# Internal: resolve the cluster selection (the -d/--dest flag, the MXC_TARGET
# env var, or the cwd inside a cluster) to the cluster directory path relative
# to the repository root. Positionals are never read as a destination: recipe
# positionals are app selectors, not clusters. Standard 2-line preamble:
#   set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
#   cd "{{ GIT_ROOT }}/$CLUSTER"; or exit 1
[group('mxc')]
[no-cd]
_cluster-root *args="":
    #!/usr/bin/env fish
    argparse --ignore-unknown 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l DEST "{{ TARGET }}"
    if set -q _flag_d
        set DEST $_flag_d
    end
    just -q mxc::_resolve-cluster "$DEST"

# Internal: resolve one app selector to a single line `<category>|<appKey>|<appName>`.
#
# The index source is the lean APP_INDEX_EXPR render: no adapter overlay, no
# per-app `adapter` read (adapter choice is a CLI decision, `--adapters`).
#
# Selection order (every name is normalized first: lowercase, `_` -> `-`):
#   1. exact `<category>/<appKey>`,
#   2. `appKey`,
#   3. `appName`,
#   4. a `mxc.app/<dir>` package directory name (cluster-local app packages),
#      only when the cluster has `mxc.app/`,
#   5. when the selector contains `/`, retry 1-4 with the basename (keeps the
#      old `<category>/<app>` UX working).
# Fails closed: zero matches lists every app; multiple distinct matches list
# the candidates.
#
# Print the namespace of one instance from its model identity. The flux recipes
# need it to locate the payload (.mxc/flux/apps/<ns>/<appName>), and the index
# expression lives only in this module.
#
# Remove stale render overlays (zz_*.cue) from a cluster root. A crashed or
# OOM-killed render leaves one behind; it imports an adapter into the cluster
# package, so the next app-index query loads the whole adapter closure and can
# die on memory.
#
# Staleness is PID LIVENESS, never age: the file is zz_<plane>.<pid>.cue and its
# owner can run for minutes (mxc::export --chunk --jobs N renders several at
# once), so an age threshold deletes a sibling render's LIVE overlay and the
# run dies with `import failed: stat ...zz_flux.<pid>.cue: no such file or
# directory`. Every caller sweeps through this one recipe, so the rule cannot
# drift between the export and render paths.
[private]
[no-cd]
_sweep-overlays root="":
    #!/usr/bin/env fish
    set -l ROOT "{{ root }}"
    test -d "$ROOT"; or exit 0
    for f in (find "$ROOT" -maxdepth 1 -type f -name 'zz_*.cue' 2>/dev/null)
        # A name without the .<pid>. suffix proves nothing, so keep it.
        # -f filters: no match yields an empty string, never the input.
        set -l pid (string replace -rf '^zz_[^.]+\.([0-9]+)\.cue$' '$1' -- (path basename $f))
        test -n "$pid"; or continue
        # Alive (or this process): never delete. A recycled pid only leaks a
        # file, a wrong delete breaks a running export.
        test "$pid" = "$fish_pid"; and continue
        kill -0 $pid 2>/dev/null; and continue
        # Dead pid AND older than 15 minutes. Pid liveness alone was not enough:
        # a nested `just` may already be gone while the `cue` it spawned is still
        # reading the package, and the sweep then removed a file that CUE had just
        # listed:
        #   import failed: stat .../zz_flux.60052.cue: no such file or directory
        # A crashed render leaves the file for a quarter of an hour; a running one
        # is never touched, whatever the process tree looks like.
        set -l age_min (math (math (date +%s) - (stat -c %Y "$f" 2>/dev/null; or stat -f %m "$f")) / 60)
        test "$age_min" -ge 15; or continue
        rm -f $f
    end

# Usage: just mxc::_app-ns <category> <appKey> [-d <cluster>]
[group('mxc')]
[no-cd]
_app-ns category="" key="" *args="":
    #!/usr/bin/env fish
    argparse --ignore-unknown 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    test -n "{{ category }}"; and test -n "{{ key }}"; or begin
        echo "usage: just mxc::_app-ns <category> <appKey>" >&2
        exit 1
    end
    set -l DEST "{{ TARGET }}"
    set -q _flag_d; and set DEST $_flag_d
    set -l CLUSTER (just -q mxc::_resolve-cluster "$DEST"); or exit 1
    cue -C (realpath "{{ GIT_ROOT }}/$CLUSTER") export --out json -e '{{ APP_INDEX_EXPR }}' |
        jq -r --arg c "{{ category }}" --arg k "{{ key }}" '.[] | select(.category == $c and .appKey == $k) | .namespace'

# Usage: just mxc::_app-resolve <selector> [-d <cluster>]
[group('mxc')]
[no-cd]
_app-resolve sel="" *args="":
    #!/usr/bin/env fish
    # Resolve a selector to category|appKey|appName. Precedence: the model
    # identity <category>/<appKey>, then the instance key, then the appName.
    # A namespace is never a selector. One CUE render, one jq per attempt.
    argparse --ignore-unknown 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l SEL "{{ sel }}"
    test -z "$SEL"; and set SEL $argv[1]
    test -z "$SEL"; and begin
        echo "usage: just mxc::_app-resolve <category/appKey|appKey|appName>" >&2
        exit 1
    end
    set -l DEST "{{ TARGET }}"
    set -q _flag_d; and set DEST $_flag_d
    set -l CLUSTER (just -q mxc::_resolve-cluster "$DEST"); or exit 1
    set -l ROOT (realpath "{{ GIT_ROOT }}/$CLUSTER")
    just -q mxc::_sweep-overlays "$ROOT"
    set -l IDX (cue -C "$ROOT" export --out json -e '{{ APP_INDEX_EXPR }}'); or exit 1
    set -l NEEDLE (string lower -- (string replace -a '_' '-' -- "$SEL"))
    for mode in catkey key name
        set -l hits (echo $IDX | jq -r --arg s "$NEEDLE" --arg m "$mode" '
            def norm: ascii_downcase | gsub("_"; "-");
            .[]
            | select(if $m == "catkey" then ((.category | norm) + "/" + (.appKey | norm)) == $s
                     elif $m == "key" then (.appKey | norm) == $s
                     else (.appName | norm) == $s end)
            | "\(.category)|\(.appKey)|\(.appName)"')
        if test (count $hits) -eq 1
            echo $hits
            exit 0
        else if test (count $hits) -gt 1
            echo "❌ Error: '$SEL' matches multiple apps:" >&2
            for h in $hits
                echo "  - "(string split '|' -- "$h")[1]"/"(string split '|' -- "$h")[2] >&2
            end
            echo "  Use <category>/<appKey> to select one." >&2
            exit 1
        end
    end
    echo "❌ Error: app '$SEL' not found in the cluster model ('$CLUSTER')." >&2
    echo $IDX | jq -r '.[] | "  - \(.category)/\(.appKey) (\(.appName), ns=\(.namespace))"' >&2
    exit 1

# Unified, adapter-agnostic export command.
#
# The adapter is a CLI decision, never a per-app model decision: select it
# with `--adapters flux` (comma list or repeated flags), or with the
# `MXC_ADAPTERS` environment variable (shell, direnv `.envrc`, or CI), or use
# the default `flux`. Precedence: --adapters flag > MXC_ADAPTERS env > flux.
#
# Export contract (AD-041): a plane is exportable when it exposes
# `adapters.<plane>.output.apps`; map entries carry appName, an optional
# namespace (defaults to appName), manifests[], and optional resourceFiles[].
# mxc::export is generic: a plane that fulfills the contract needs ZERO
# mxc.just changes. Flux fulfills it today. Flux is the only ENABLED
# deployment path today; the kluctl plane is deferred and will return (it
# declares no #Bind, so it is not selectable through --adapters today).
# Serialization root: every plane writes .mxc/<plane>/<output-type>/.
# `apps` is the per-instance manifest output type — an instance is usually a
# Kubernetes application, but it can be any projected instance (for example
# an AWS load balancer). Other output types may follow (for example terraform
# vars). Flux apps serialize to .mxc/flux/apps/<ns>/<app>/.
# List the app instances of one cluster: instance namespace, category/appKey,
# appName and whether a Flux payload exists for it (read from .mxc/flux/apps,
# so it reflects the last export, not a fresh render).
#
# Usage: just mxc::apps [-f/--filter TEXT] [-d/--dest <cluster>]
#   -f is a case-insensitive substring over all columns: `traefik`,
#   `zone-service`, `infra/`. A flag, not a positional, because a leading `-d`
#   would otherwise bind to the positional.
# Print the app instances of one cluster: one cue export, one jq.
#
# Usage: just mxc::ls [category] [-n/--ns] [-d/--dest <cluster>]
#   just mxc::ls                      # cicd/woodpecker, cicd/harbor, ...
#   just mxc::ls networking           # only that category
#   just mxc::ls -n                   # append the instance namespace
[group('mxc')]
[no-cd]
ls *args="":
    #!/usr/bin/env fish
    argparse --ignore-unknown 'd/dest=' 'c/category=' 'n/ns' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l CAT ""
    set -q _flag_category; and set CAT $_flag_category
    test -z "$CAT"; and test (count $argv) -ge 1; and set CAT $argv[1]
    set -l DEST "{{ TARGET }}"
    set -q _flag_d; and set DEST $_flag_d
    set -l CLUSTER (just -q mxc::_resolve-cluster "$DEST"); or exit 1
    set -l ROOT (realpath "{{ GIT_ROOT }}/$CLUSTER")
    just -q mxc::_sweep-overlays "$ROOT"
    set -l NS 0
    set -q _flag_ns; and set NS 1
    cue -C "$ROOT" export --out json -e '[for c, apps in cluster.apps for k, a in apps {id: c + "/" + k, ns: (a & {kustomize: {namespace: string}}).kustomize.namespace}]' |
        jq -r --arg c "$CAT" --argjson n "$NS" '.[] | select($c == "" or (.id | startswith($c + "/"))) | if $n == 1 then "\(.id)  \(.ns)" else .id end'


[group('mxc')]
[no-cd]
apps *args="":
    #!/usr/bin/env fish
    # Table view: category/appKey, namespace, appName, and whether a flux
    # payload exists. FLUX reads .mxc/flux/apps (what the plane actually
    # deploys); "-" means no payload has been exported yet.
    argparse --ignore-unknown 'd/dest=' 'f/filter=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l DEST "{{ TARGET }}"
    set -q _flag_d; and set DEST $_flag_d
    set -l FILTER ""
    set -q _flag_filter; and set FILTER $_flag_filter
    set -l CLUSTER (just -q mxc::_resolve-cluster "$DEST"); or exit 1
    set -l ROOT (realpath "{{ GIT_ROOT }}/$CLUSTER")
    just -q mxc::_sweep-overlays "$ROOT"
    set -l OUT "$ROOT/.mxc/flux/apps"
    set -l EXPORTED 0
    test -d "$OUT"; and set EXPORTED 1
    set -l FLUX_DIRS
    for d in "$OUT"/*/*/
        test -d "$d"; and set -a FLUX_DIRS (string join / -- (path basename (path dirname $d)) (path basename $d))
    end
    cue -C "$ROOT" export --out json -e '{{ APP_INDEX_EXPR }}' | jq -r '.[] | [.category + "/" + .appKey, .namespace, .appName] | @tsv' |
        while read -l row
            set -l f (string split \t -- "$row")
            set -l flux "-"
            test $EXPORTED -eq 1; and set flux no
            test $EXPORTED -eq 1; and contains -- "$f[2]/$f[3]" $FLUX_DIRS; and set flux yes
            printf '%s\t%s\t%s\t%s\n' "$f[1]" "$f[2]" "$f[3]" "$flux"
        end |
        awk -F'\t' -v pat="$FILTER" '
            { if (pat != "" && index(tolower($0), tolower(pat)) == 0) next
              n++; for (i = 1; i <= 4; i++) { c[n, i] = $i; if (length($i) > w[i]) w[i] = length($i) } }
            END { h[1]="CATEGORY/APPKEY"; h[2]="NAMESPACE"; h[3]="APPNAME"; h[4]="FLUX"
              for (i = 1; i <= 4; i++) if (length(h[i]) > w[i]) w[i] = length(h[i])
              printf "%-*s  %-*s  %-*s  %s\n", w[1], h[1], w[2], h[2], w[3], h[3], h[4]
              for (r = 1; r <= n; r++) printf "%-*s  %-*s  %-*s  %s\n", w[1], c[r,1], w[2], c[r,2], w[3], c[r,3], c[r,4] }'
    if test $EXPORTED -eq 0
        echo "ℹ No flux payload yet (run: just mxc::export -d $CLUSTER)" >&2
    end

#
# Usage: just mxc::export [app] [--adapters flux] [--chain '<cue list expr>'] [--pkg <import-path>] [-e/--expr <expr>] [--chunk] [-d/--dest <cluster>]
# Examples:
#   just mxc::export -d mxc-clusters/cluster-home                    # all apps, flux
#   just mxc::export podinfo -d mxc/demo/cluster-flux                # one app, flux
#   just mxc::export -e cluster.network -d mxc-clusters/cluster-home  # raw CUE expression
[group('mxc')]
[no-cd]
export *args="":
    #!/usr/bin/env fish
    set -l raw (string split -n ' ' -- "{{ args }}")
    argparse --ignore-unknown 'd/dest=' 'a/adapters=+' 'c/chain=' 'P/pkg=' 'e/expr=' 'C/chunk' 'j/jobs=' 'force' -- $raw; or exit 1
    # Chunked export width. Each app is a separate `cue` process (~6 s of package
    # load), so the wall time is dominated by startup, not by the app itself:
    # 41 apps serial ≈ 4 min, at 6 in parallel ≈ 45 s. 6 keeps the memory of a
    # bounded run (AD-033) while still using a modern workstation.
    set -l CHUNK_JOB 6
    if set -q _flag_jobs
        set CHUNK_JOB $_flag_jobs
    end

    set -l DEST "{{ TARGET }}"
    if set -q _flag_d
        set DEST $_flag_d
    end

    # The first positional is always the app selector; the cluster comes
    # from -d/--dest, MXC_TARGET, or the cwd only.
    set -l APP ""
    if test (count $argv) -ge 1
        set APP $argv[1]
    end

    set -l CLUSTER (just -q mxc::_resolve-cluster "$DEST"); or exit 1
    set -l ROOT (realpath "{{ GIT_ROOT }}/$CLUSTER")
    just -q mxc::_sweep-overlays "$ROOT"
    # Repo-root-relative print path: out roots print without the workstation
    # prefix (no absolute home-directory paths in the status output).
    set -l repo_root (realpath "{{ GIT_ROOT }}")

    # Raw CUE expression escape hatch (covers the old flux-cue-export path).
    if set -q _flag_e
        cue -C "$ROOT" export -e "$_flag_e" --out yaml
        exit $status
    end

    # Adapter selection: --adapters flag > MXC_ADAPTERS env > default flux.
    # Comma lists and repeated flags both work; duplicates are dropped and the
    # first occurrence wins (order is kept).
    set -l ADAPTERS
    set -l raw_list
    if set -q _flag_adapters
        set raw_list $_flag_adapters
    else if set -q MXC_ADAPTERS; and test -n "$MXC_ADAPTERS"
        set raw_list (string split -n ',' -- "$MXC_ADAPTERS")
    end
    if test (count $raw_list) -eq 0
        set ADAPTERS flux
    else
        for item in $raw_list
            for a in (string split -n ',' -- "$item")
                not contains -- $a $ADAPTERS; and set -a ADAPTERS $a
            end
        end
    end

    # Kluctl is a PROJECT plane (AD-041 "other output types"): it serializes
    # a whole kluctl project under .mxc/kluctl/, not per-app payload dirs, so
    # the generic per-app loop below does not apply. Delegate, then continue
    # with any remaining adapters.
    if contains -- kluctl $ADAPTERS
        just mxc::kluctl::_export -d "$CLUSTER"; or exit 1
        set -l _rest
        for _a in $ADAPTERS
            test "$_a" = kluctl; or set -a _rest $_a
        end
        if test (count $_rest) -eq 0
            exit 0
        end
        set ADAPTERS $_rest
    end

    # Category selector: `just mxc::export infra` renders every app of that
    # categories/<name> group. A name that also resolves as an app selector
    # keeps the app meaning; this only fires for a bare category.
    if test -n "$APP"; and test (count (string split / -- "$APP")) -eq 1
        set -l cat_hits (cue -C "$ROOT" export --out json -e '{{ APP_INDEX_EXPR }}' 2>/dev/null |
            jq -r --arg c (string lower -- "$APP") '.[] | select((.category|ascii_downcase) == $c) | "\(.category)/\(.appKey)"')
        if test (count $cat_hits) -gt 0; and test (count (just -q mxc::_app-resolve "$APP" -d "$CLUSTER" 2>/dev/null)) -eq 0
            echo "▶ Category '$APP': "(count $cat_hits)" app instance(s)"
            set -l failed 0
            for ch in $cat_hits
                if not just -q mxc::export "$ch" --adapters (string join ',' -- $ADAPTERS) -d "$CLUSTER" 2>/dev/null
                    echo "  ℹ $ch skipped (no output in the '(string join , $ADAPTERS)' plane)" >&2
                    set failed (math $failed + 1)
                end
            end
            exit 0
        end
    end

    set -l chain_args
    if set -q _flag_c
        set chain_args --chain "$_flag_c"
    end

    # Planes whose #Bind declares appFilter (fast single-app selection in the
    # render). Extend the list when a plane's bind gains appFilter.
    set -l FILTER_PLANES flux

    # Dormant double-claim guard (AD-041): collect `plane|appName` claims in
    # the write loop. One app claimed by two selected planes fails loudly;
    # with one selectable plane today the guard cannot fire.
    set -l CLAIMED

    # List the available apps for the fail-closed selector errors.
    function _available --argument-names list_root
        echo "  Available apps:" >&2
        printf '%s\n' (cue -C "$list_root" export --out json -e '{{ APP_INDEX_EXPR }}' | jq -r '.[] | "  - \(.category)/\(.appKey) (\(.appName), ns=\(.namespace))"') >&2
    end

    # An app can exist in the cluster model and still have no output in the
    # selected plane: it is bound to another plane only (a kluctl-only app
    # asked for by the flux plane, for example). Say that, and point at the
    # qualified selector when the appName is shared by several app keys.
    function _no_plane_output --argument-names plane app sel_key sel_name list_root
        echo "❌ Error: '$app' has no output in the '$plane' plane (it is bound to another engine)." >&2
    end

    for ADAPTER in $ADAPTERS
        # Plane name: the adapter name, or the last path segment of --pkg.
        set -l plane "$ADAPTER"
        set -l pkg_args
        if set -q _flag_pkg
            set plane (path basename "$_flag_pkg")
            set pkg_args --pkg "$_flag_pkg"
        end

        # Plane validation (not vendored vs vendored-but-deferred without
        # #Bind) is the render's single gate: it fails closed with the
        # accurate message before any evaluation. A cluster-inline
        # `#Projection` binding or an explicit --pkg bypasses it there.

        # Output root: .mxc/<plane>/apps under the cluster root — the plane's
        # per-instance manifest output type (AD-041). The recipe does not cd,
        # so every path under the out root must be anchored to $ROOT.
        set -l out_root "$ROOT/.mxc/$plane/apps"

        # Source-stamp cache. A full-plane export is a pure function of the CUE
        # sources; a selector, an expression, a chain or a package override is
        # not cacheable. Nothing newer than the stamp means the payload on disk
        # is exactly what a render would produce again.
        set -l stamp "$ROOT/.mxc/.export-$plane.stamp"
        if test -z "$APP"; and not set -q _flag_e; and not set -q _flag_c; and not set -q _flag_P; and not set -q _flag_chunk; and not set -q _flag_force
            if test -f "$stamp"; and test -d "$out_root"
                set -l newer (find "$ROOT" -type f -newer "$stamp" -not -path '*/.mxc/*' -not -path '*/.git/*' -not -path '*/.build/*' -print -quit 2>/dev/null)
                if test -z "$newer"
                    echo "✓ '$plane' payload up to date (no source change since last export; --force to rebuild)"
                    continue
                end
            end
        end

        # Bounded-memory path (flux, no selector): one CUE process per app,
        # with progress and per-app error isolation. Output is identical to
        # the monolith because each app is written to its own directory.
        # The chunk list is filtered to the plane's own apps (index `.flux`):
        # kluctl-bound apps have no flux output and the strict per-app
        # selector correctly rejects them — the monolith render skips them
        # by the projection gate, so the chunk path must too.
        if test "$plane" = flux; and test -z "$APP"; and set -q _flag_chunk
            set -l chunk_apps (cue -C "$ROOT" export --out json -e '{{ APP_INDEX_EXPR }}' | jq -r '[.[] | select(.flux == true) | "\(.category)/\(.appKey)"] | sort | .[]')
            echo "  Exporting "(count $chunk_apps)" apps, $CHUNK_JOB at a time"
            printf '%s\n' $chunk_apps | xargs -P "$CHUNK_JOB" -I APP \
                just -q mxc::export APP --adapters flux -d "$CLUSTER" $chain_args; or exit 1
            continue
        end

        # Optional single-app selector. Fast path (--sel) only for planes
        # whose bind declares appFilter; other planes render full and pick
        # the matching appName below.
        set -l sel_args
        set -l sel_key ""
        set -l sel_name ""
        if test -n "$APP"
            # Strict resolution: <category>/<appKey>, then the bare appKey,
            # then the appName. No re-routing, no suggestions: an app that is
            # bound to another plane is simply reported as such.
            set -l resolved (just -q mxc::_app-resolve "$APP" -d "$CLUSTER"); or exit 1
            set -l rf (string split '|' -- "$resolved")
            set sel_key "$rf[1]/$rf[2]"
            set sel_name "$rf[3]"
            set -l index_json (cue -C "$ROOT" export --out json -e '{{ APP_INDEX_EXPR }}' 2>/dev/null)
            set -l probe (echo "$index_json" |
                jq -r --arg k "$sel_key" '.[] | select("\(.category)/\(.appKey)" == $k) | "\(.flux) \(.kluctl)"')
            set -l wants "unknown"
            if test -n "$probe"
                set -l flags (string split ' ' -- "$probe")
                set wants "false"
                test "$plane" = flux; and set wants "$flags[1]"
                test "$plane" = kluctl; and set wants "$flags[2]"
            end
            if test "$wants" != "true"
                _no_plane_output "$plane" "$APP" "$sel_key" "$sel_name" "$ROOT" "$index_json"
                exit 1
            end
            if contains -- $plane $FILTER_PLANES
                set sel_args --sel "$sel_key"
            end
        end

        # Generic contract render: adapters.<plane>.output.apps. The render
        # can take tens of seconds on a full tree; keep the pre-render marker
        # so it does not read as a hang. A single-app render is fast and the
        # per-app completion line below is the only status output.
        if test -z "$APP"
            echo "▶ Exporting '$plane' manifests from CUE"
        end
        set -l apps_json (just -q mxc::cue::render --dest "$ROOT" --plane "$plane" $pkg_args --expr "adapters.$plane.output.apps" --fmt json $sel_args $chain_args)
        if test $status -ne 0
            echo "❌ Error: the '$plane' export render failed for cluster '$CLUSTER' (see the message above)." >&2
            exit 1
        end
        set -l app_keys (echo $apps_json | jq -r 'keys[]' 2>/dev/null)
        if test -z "$apps_json"; or test (count $app_keys) -eq 0
            if test -n "$sel_key"
                _no_plane_output "$plane" "$APP" "$sel_key" "$sel_name" "$ROOT" "$index_json"
                exit 1
            end
            echo "ℹ No applications in the '$plane' plane output"
            if test -d "$out_root"
                rm -rf "$out_root"
            end
            continue
        end

        if test -n "$sel_key"
            # Pick the resolved app from the output. The filtered fast path has
            # one key; a full render keeps the appName match.
            set -l APP_KEY ""
            if test (count $app_keys) -eq 1
                set APP_KEY $app_keys[1]
            else
                set -l matches (echo $apps_json | jq -r --arg n "$sel_name" '[to_entries[] | select(.value.appName == $n) | .key] | .[]' 2>/dev/null)
                if test (count $matches) -eq 1
                    set APP_KEY $matches[1]
                end
            end
            if test -z "$APP_KEY"
                _no_plane_output "$plane" "$APP" "$sel_key" "$sel_name" "$ROOT" "$index_json"
                exit 1
            end
            if test (echo $apps_json | jq -r --arg k "$APP_KEY" '.[$k].appName // empty') != "$sel_name"
                echo "❌ Error: app '$APP' resolved to appName '$sel_name' but the '$plane' plane exported a different app." >&2
                exit 1
            end
            set app_keys $APP_KEY
        else if test -d "$out_root"
            # Full render: remove stale app directories of this out root.
            set -l active_app_paths
            for app in $app_keys
                set -l a_name (echo $apps_json | jq -r ".[\"$app\"].appName")
                set -l a_ns (echo $apps_json | jq -r ".[\"$app\"].namespace // \"$a_name\"")
                set -a active_app_paths "$a_ns/$a_name"
            end
            for existing_dir in (find "$out_root" -mindepth 2 -maxdepth 2 -type d 2>/dev/null)
                set -l rel_path (string replace "$out_root/" "" "$existing_dir")
                if not contains $rel_path $active_app_paths
                    echo "  🗑 Removing stale app directory: $existing_dir"
                    rm -rf "$existing_dir"
                end
            end
            for legacy_dir in (find "$out_root" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)
                # A namespace-grouping dir legitimately holds top-level yaml
                # files (namespaces.yaml, helmrepo-<name>.yaml) AND app
                # subdirectories with their own kustomization.yaml. Legacy
                # flat layout = top-level yaml WITHOUT any app subdirectory.
                if test (count (find "$legacy_dir" -mindepth 1 -maxdepth 1 -type f \( -name "*.yaml" -o -name "*.yml" \) 2>/dev/null)) -gt 0; and not test (count (find "$legacy_dir" -mindepth 2 -maxdepth 2 -type f -name kustomization.yaml 2>/dev/null)) -gt 0
                    echo "  🗑 Removing legacy flat app directory: $legacy_dir"
                    rm -rf "$legacy_dir"
                end
            end
        end

        # The ADAPTER declares the files and where they live. MXC writes them
        # verbatim under the cluster root; it knows no plane layout. A plane
        # that configures a controller (Flux) puts the read path in that
        # controller's own manifest, not here.
        mkdir -p "$out_root"
        # Status lines print the MODEL selector (category/appKey) — the
        # form mxc::flux::diff/apply take. One lookup list per run.
        set -l SEL_OF (cue -C "$ROOT" export --out json -e '{{ APP_INDEX_EXPR }}' 2>/dev/null |
            jq -r '.[] | .namespace + "/" + .appName + " " + .category + "/" + .appKey')
        set -l no_files 0
        for app in $app_keys
            # The payload key IS ns/appName — split it; no jq calls needed.
            set -l app_ns (string split / -- $app)[1]
            set -l app_name (string split / -- $app)[2]
            for c in $CLAIMED
                set -l cf (string split '|' -- "$c")
                if test "$cf[2]" = "$app_name"; and test "$cf[1]" != "$plane"
                    echo "❌ Error: app '$app_name' is claimed by two planes: $cf[1] and $plane. Select one." >&2
                    exit 1
                end
            end
            set -a CLAIMED "$plane|$app_name"
            set -l app_json "$out_root/$app_ns/.$app_name.json"
            mkdir -p "$out_root/$app_ns"
            echo $apps_json | jq -c ".[\"$app\"]" > "$app_json"
            # Skip apps the plane gives no files (renderer-only planes)
            # without per-app noise; one summary line prints after the loop.
            set -l rows (jq -c '.files // {} | to_entries[] | select((.value | length) > 0)' "$app_json")
            if test (count $rows) -eq 0
                set no_files (math $no_files + 1)
                rm -f "$app_json"
                continue
            end
            # A full export owns each app directory: drop payload files the
            # adapter no longer emits (a stale file survives otherwise and keeps
            # being applied by the root kustomization). Subdirectories are left
            # alone: chart-less apps keep their manifests/ tree.
            find "$out_root/$app_ns/$app_name" -maxdepth 1 -type f -name '*.yaml' ! -name 'kustomization.yaml' -delete 2>/dev/null
            for row in $rows
                set -l rel (echo $row | jq -r '.key')
                set -l docs (echo $row | jq -c '.value[]')
                set -l target "$ROOT/$rel"
                mkdir -p (path dirname "$target")
                for doc in $docs
                    echo "---"
                    echo "$doc" | yq -P
                end > "$target"
            end
            # Single status line per app: the MODEL selector
            # (category/appKey — copy-paste ready for mxc::flux::diff/apply).
            set -l sel (printf '%s\n' $SEL_OF | awk -v k="$app_ns/$app_name" '$1==k{print $2}')
            echo "✓ Exported '$plane' manifests for $sel → "(string replace "$repo_root/" "" "$out_root")
            rm -f "$app_json"
        end
        # Staged-app bootstrap aggregator (flux). Adapter-declared install
        # halves land in .mxc/<plane>/bootstrap/<ns>/<app>.yaml; the stage needs
        # one kustomization listing them. Generated here, not in CUE: enumerating
        # every app while building one app's own `files` is a cycle there.
        set -l boot_dir "$ROOT/.mxc/$plane/bootstrap"
        if test "$plane" = flux; and test -d "$boot_dir"
            set -l boot_files (find "$boot_dir" -mindepth 2 -maxdepth 2 -type f -name '*.yaml' ! -name 'kustomization.yaml' 2>/dev/null | sort)
            if test (count $boot_files) -gt 0
                # ONE temp per process, then one move. A shared ".tmp" name loses
                # under --chunk --jobs N: two exports write the same path, the
                # first mv wins and the second dies with
                #   mv: cannot stat '.../kustomization.yaml.tmp': No such file
                # The content is identical either way, so the last move wins.
                set -l boot_tmp "$boot_dir/kustomization.yaml.tmp.$fish_pid"
                begin
                    echo "apiVersion: kustomize.config.k8s.io/v1beta1"
                    echo "kind: Kustomization"
                    echo "resources:"
                    for f in $boot_files
                        printf '  - ./%s\n' (string replace "$boot_dir/" "" "$f")
                    end
                end > "$boot_tmp"
                mv "$boot_tmp" "$boot_dir/kustomization.yaml"
            else
                rm -f "$boot_dir/kustomization.yaml"
            end
        end
        if test $no_files -gt 0
            echo "  ℹ Plane '$plane': $no_files of "(count $app_keys)" apps declare no files; nothing written for them." >&2
        end
        # Kustomize index of the app dirs this output type produced. Generated
        # from what was written, so a single-app export keeps the other dirs.
        # The once-per-ns namespaces.yaml files are indexed too: with
        # prune=true on the root Kustomization, a Namespace missing from the
        # accumulated set is deleted in-cluster (prune safety).
        if test (count (find "$out_root" -mindepth 3 -maxdepth 3 -type f -name kustomization.yaml 2>/dev/null)) -gt 0
            begin
                echo "apiVersion: kustomize.config.k8s.io/v1beta1"
                echo "kind: Kustomization"
                echo "resources:"
                # Namespace-level shared files first (depth-2: namespaces.yaml,
                # helmrepo-<name>.yaml), then the app dirs (depth-3
                # kustomization.yaml); each list sorted. LC_ALL=C pins the
                # collation: shell sort is otherwise locale-dependent and two
                # workstations produce differently-ordered aggregators
                # (observed 2026-11-24: env-monitor vs env-monitor-loki and
                # gitops vs gitops-ui flip between glibc UTF-8 and byte
                # collation), churning git after every cross-machine pull.
                for f in (find "$out_root" -mindepth 2 -maxdepth 2 -type f \( -name "*.yaml" -o -name "*.yml" \) 2>/dev/null | LC_ALL=C sort)
                    echo "  - ./"(string replace "$out_root/" "" "$f")
                end
                for k in (find "$out_root" -mindepth 3 -maxdepth 3 -type f -name kustomization.yaml 2>/dev/null | LC_ALL=C sort)
                    echo "  - ./"(string replace "$out_root/" "" (path dirname "$k"))
                end
            end > "$out_root/kustomization.yaml.tmp.$fish_pid"
            # Atomic promote: with --jobs > 1 several exports rewrite this file, and a
            # reader must never see a half-written aggregator. The temp name carries
            # the pid, otherwise concurrent writers collide on the same path and all
            # but one fail with "mv: cannot stat ... .tmp".
            mv "$out_root/kustomization.yaml.tmp.$fish_pid" "$out_root/kustomization.yaml"
        end
        if test -z "$APP"
            mkdir -p (path dirname "$stamp")
            touch "$stamp"
        end
        find "$out_root" -mindepth 1 -maxdepth 1 -type d -empty -delete 2>/dev/null; or true
        # A plane that declares no files leaves no empty out root behind.
        rmdir "$out_root" (path dirname "$out_root") 2>/dev/null; or true
    end

# Compile and display the fully projected variables of a single application directly to stdout
# Usage: just mxc::show <app> [-d/--dest <cluster>]
#   Cluster: -d/--dest flag > MXC_TARGET env > cluster dir in the cwd.
[group('mxc')]
[no-cd]
show *args="":
    #!/usr/bin/env fish
    argparse --ignore-unknown 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    set -l APP ""
    if test (count $argv) -ge 1
        set APP $argv[1]
    end
    if test -z "$APP"
        echo "✗ Usage: just mxc::show <app> [-d/--dest <cluster>]" >&2
        exit 1
    end
    just -q mxc::cue::render --dest "$CLUSTER" --plane catalog --expr "adapters.catalog.apps.\"$APP\"" 2>/dev/null; or begin
        printf "\033[31m❌ Error: Application '%s' is not defined inside target '%s'!\033[0m\n" "$APP" "$CLUSTER" >&2
        exit 1
    end

# Compile and display the flat services catalog of all active workloads directly to stdout
# Usage: just mxc::show-catalog [-d/--dest <cluster>]
#   Cluster: -d/--dest flag > MXC_TARGET env > cluster dir in the cwd.
[group('mxc')]
[no-cd]
show-catalog *args="":
    #!/usr/bin/env fish
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    just -q mxc::cue::render --dest "$CLUSTER" --plane catalog --expr "adapters.catalog.services"

# List all active services configured across the cluster
# Usage: just mxc::list [-d/--dest <cluster>]
#   Cluster: -d/--dest flag > MXC_TARGET env > cluster dir in the cwd.
[group('mxc')]
[no-cd]
list *args="":
    #!/usr/bin/env fish
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    just -q mxc::cue::render --dest "$CLUSTER" --plane catalog --expr "adapters.catalog.services"

# Display a simplified key-value mapping of all active services to their primary DNS/FQDN endpoints
# Usage: just mxc::list-services [-d/--dest <cluster>]
#   Cluster: -d/--dest flag > MXC_TARGET env > cluster dir in the cwd.
[group('mxc')]
[no-cd]
list-services *args="":
    #!/usr/bin/env fish
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    just -q mxc::cue::render --dest "$CLUSTER" --plane catalog --expr "adapters.catalog.endpoints"

# Sync CUE packages/libraries (such as mxc-library) via vendir if vendir.yml exists
# Usage: just mxc::vendir-sync [-d <cluster>]
[group('mxc')]
[no-cd]
vendir-sync *args="":
    #!/usr/bin/env fish
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    cd "{{ GIT_ROOT }}/$CLUSTER"; or exit 1

    test -f vendir.yml; and vendir sync

# Synchronize custom CUE schemas to JSON Schema and harvest upstream application valuesSchema definitions
# Usage: just mxc::schema-sync [-d/--dest <cluster>]
#   Cluster: -d/--dest flag > MXC_TARGET env > cluster dir in the cwd.
[group('mxc')]
[no-cd]
schema-sync *args="":
    #!/usr/bin/env bash
    set -euo pipefail
    # Cluster selection: -d/--dest flag, else the MXC_TARGET env.
    DEST="{{ TARGET }}"
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -d|--dest) DEST="${2:-}"; shift 2 ;;
            --dest=*) DEST="${1#*=}"; shift ;;
            *) shift ;;
        esac
    done
    echo "▶ Exporting custom CUE schemas to JSON Schema..."
    mkdir -p {{ GIT_ROOT }}/docs/generated-schema/apps
    # #Network and #KubeSpec are model definitions: they live in ./schema/mxc.
    (cd {{ _module_dir }} && cue export ./schema/mxc -e '#Network' --out jsonschema) > {{ GIT_ROOT }}/docs/generated-schema/vars-net.schema.json
    (cd {{ _module_dir }} && cue export ./schema/mxc -e '#KubeSpec' --out jsonschema) > {{ GIT_ROOT }}/docs/generated-schema/vars-k8s.schema.json
    (cd {{ _module_dir }} && cue export ./schema/mxc -e '#Defaults' --out jsonschema) > {{ GIT_ROOT }}/docs/generated-schema/defaults.schema.json
    (cd {{ _module_dir }} && cue export ./schema/mxc --out jsonschema -e '#Cluster') > {{ GIT_ROOT }}/docs/generated-schema/mxc-cluster.schema.json
    echo "✓ Exported core JSON schemas into docs/generated-schema/."

    echo "▶ Harvesting application valuesSchema definitions for target $DEST..."
    PKG_ARGS=""
    APPS_JSON=$(cd "{{ GIT_ROOT }}" && just -q mxc::cue::render --dest "$DEST" --plane catalog --expr "adapters.catalog.services" --fmt json 2>/dev/null || echo "[]")
    echo "$APPS_JSON" | jq -r '.[] | select(.valuesSchema != null) | "\(.name) \(.valuesSchema)"' | while read -r name url; do
        if [[ -n "$name" && -n "$url" ]]; then
            echo "  ↓ Fetching schema for $name from $url..."
            if [[ "$url" =~ ^https?:// ]]; then
                curl -sSL "$url" -o "{{ GIT_ROOT }}/docs/generated-schema/apps/${name}.schema.json" || echo "    ⚠️ Warning: Could not download $url"
            elif [[ "$url" =~ ^file:// ]]; then
                cp "${url#file://}" "{{ GIT_ROOT }}/docs/generated-schema/apps/${name}.schema.json" 2>/dev/null || true
            fi
        fi
    done
    echo "✓ Completed harvesting values schemas."

# Scaffold a declarative vendir.yml for non-OCI Git dependencies (mxc, mxc-library)
[group('mxc-dev')]
[no-cd]
vendir-init target=".":
    #!/usr/bin/env bash
    set -euo pipefail
    DEST="{{ target }}"
    mkdir -p "$DEST"
    cat <<'EOF' > "$DEST/vendir.yml"
    apiVersion: vendir.k14s.io/v1alpha1
    kind: Config
    minimumRequiredVersion: 0.30.0

    directories:
      - path: cue.mod/pkg/github.com/epcim/mxc
        contents:
          - path: .
            git:
              url: https://github.com/epcim/mxc.git
              ref: main
            includePaths:
              - module/**/*
            excludePaths:
              - cue.mod/pkg/**

      - path: cue.mod/pkg/github.com/epcim/mxc-library
        contents:
          - path: .
            git:
              url: https://github.com/epcim/mxc-library.git
              ref: main
            includePaths:
              - module/**/*
            excludePaths:
              - cue.mod/pkg/**
    EOF
    echo "✓ Generated $DEST/vendir.yml"
    echo ""
    echo "To fetch dependencies from upstream Git:"
    echo "  cd $DEST && vendir sync"

