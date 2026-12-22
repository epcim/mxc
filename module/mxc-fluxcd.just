# Flux plane recipes (AD-041), mounted by mxc.just as the nested mxc::flux::
# module. Recipes are unprefixed inside the module (diff, diff-cr, init,
# apply, release, status); call them directly: just mxc::flux::diff <app>. The
# recipes call core helpers across the module boundary (mxc::_cluster-root,
# mxc::export, mxc::_app-resolve), so the module is used through mxc.just,
# not standalone.

set quiet := true
set positional-arguments := true

# Per-object `kubectl apply` lines are noise in normal use. Set
# MXC_VERBOSE=1 to show them; the suffix renders empty then.
_NO_VERBOSE := if env('MXC_VERBOSE', '') == "1" { "" } else { ">/dev/null" }

MXC_DIR := source_dir()
# GIT_ROOT is the real git repository root: env override, else the parent of
# the mxc checkout (module/ is one level below the checkout root).
GIT_ROOT := env_var_or_default("GIT_ROOT", MXC_DIR / "../..")
TARGET := env('MXC_TARGET', '')
[private]
_module_dir := if path_exists(source_dir() + "/module/cue.mod") == "true" { source_dir() + "/module" } else if path_exists(source_dir() + "/schema") == "true" { source_dir() } else { MXC_DIR + "/module" }

# ============================================================================
# STAGE: FLUX GITOPS & SERVER-SIDE APPLY
# ============================================================================

# Local-change preview: server-side dry-run of the WHOLE local tree against
# the live cluster (AD-044). Flux 2.10 has no 'flux diff helmrelease' — the
# supported surface is 'flux diff kustomization <name> --path <dir>':
#   flux diff kustomization flux-system -n flux-system --path .
# reads the live root Kustomization, builds the LOCAL directory in its place
# (the exported payload plus the cluster's tracked manifests), dry-run
# applies it server-side, and prints the object diff vs the cluster —
# "preview local changes as they were applied on the cluster".
#   just mxc::flux::diff <app>  -> refresh that app's export first, then the
#                                 whole-tree preview (the diff is never
#                                 scoped to one app)
#   just mxc::flux::diff        -> whole-tree preview, no export refresh
# The CR-level kubectl SSA diff of the exported files alone is parked as
# 'diff-cr'. The app argument is <namespace>/<app>, a bare app name, a
# package name, or <category>/<appKey>. Requires flux CLI >= 2.10 (the
# diff-kustomization --path flag).
[group('flux')]
[no-cd]
diff *args="":
    #!/usr/bin/env fish
    # argparse rebuilds $argv to the leftover positionals (the app selector);
    # flags are consumed. The cluster selection is parsed separately below.
    argparse --ignore-unknown 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    cd "{{ GIT_ROOT }}/$CLUSTER"; or exit 1

    set -l APP ""
    if test (count $argv) -ge 1
        set APP $argv[1]
    end

    if not command -q flux
        echo "❌ Error: flux CLI (>= 2.3) not found in PATH. It provides 'flux diff helmrelease|kustomization' — the server-side application render diff." >&2
        exit 1
    end

    # flux CLI exit codes are coarser than kubectl's: 1 means BOTH
    # "differences found" and "command error" (bad flag, flux < 2.3 with no
    # 'diff' subcommand, unreachable context), and errors print to stderr.
    # So this helper captures NOTHING: flux's stdout AND stderr stream to the
    # terminal, and a non-zero exit is annotated. A swallowed stderr used to
    # make version/flag errors look exactly like a clean diff.
    function __fd
        flux diff $argv
        set -l st $status
        if test $st -ne 0
            echo "ℹ flux diff exited $st (flux: 1 = differences found OR error — see the output above; ≥2 = error)." >&2
        end
    end

    if test -z "$APP"
        # No app: the preview reads the tracked tree as-is. Run
        # `just mxc::export -d <cluster>` first when the CUE model changed.
        if not test -d ".mxc/flux/apps"
            echo "❌ Error: No exported manifests in .mxc/flux/apps. Run 'just mxc::export -d \"$CLUSTER\"' first." >&2
            exit 1
        end
    else
        # App argument: refresh that one app's export (fast selector path).
        # The preview itself always covers the whole tree — the same
        # accumulation the root flux-system Kustomization reconciles.
        echo "▶ 1. Exporting app '$APP' from CUE"
        just mxc::export "$APP" --adapters flux -d "$CLUSTER"; or exit 1
    end

    # Whole-tree local-change preview: the live root Kustomization, its
    # spec.path replaced by the local directory, dry-run applied server-side,
    # diffed against the cluster.
    echo "▶ 2. Previewing local changes for the whole tree (flux diff kustomization flux-system --path ., server-side dry-run)"
    __fd kustomization flux-system -n flux-system --path .

# Resolve the exported payload directory for one app: .mxc/flux/apps/<ns>/<app>.
# Prints the directory; fails closed on ambiguity or no match. Helper for
# diff/diff-cr; the app selector is the first positional plus -d for cluster.
# A `<namespace>/<app>` argument names the directory directly. Every other
# selector resolves through the app index (package names and underscore keys
# map to the appName directory).
[group('flux')]
[no-cd]
_payload-dir *args="":
    #!/usr/bin/env fish
    argparse --ignore-unknown 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    cd "{{ GIT_ROOT }}/$CLUSTER"; or exit 1
    set -l APP $argv[1]

    if string match -q '*/*' -- "$APP"; and test -d ".mxc/flux/apps/$APP"
        echo ".mxc/flux/apps/$APP"
        exit 0
    end
    set -l resolved (just -q mxc::_app-resolve "$APP" -d "$CLUSTER"); or exit 1
    set -l rf (string split '|' -- "$resolved")
    set -l matches (find .mxc/flux/apps -mindepth 2 -maxdepth 2 -type d -name "$rf[3]" 2>/dev/null)
    if test (count $matches) -eq 1
        echo $matches[1]
    else if test (count $matches) -gt 1
        echo "❌ Error: App '$APP' matches multiple namespaces: "(string join ", " $matches)". Use <namespace>/<app>." >&2
        exit 1
    else
        echo "❌ Error: App '$APP' not found in .mxc/flux/apps. Available targets:" >&2
        find .mxc/flux/apps -mindepth 2 -maxdepth 2 -type d 2>/dev/null | string replace ".mxc/flux/apps/" "  - " >&2
        exit 1
    end

# CR-level diff (PARKED, AD-044): kubectl diff --server-side over the exported
# Flux objects themselves (HelmRelease/Kustomization CRs, root gotk files).
# It compares the CR SPECS against the live objects — it does NOT show the
# rendered application resources. For the real application diff use 'diff'.
# Usage: just mxc::flux::diff-cr [app] [-d <cluster>]
# With an app: exports that ONE app into .mxc/flux/apps/<ns>/<app>/ and diffs
# it. Without: diffs the root Flux manifests plus everything in .mxc/flux/apps.
# The app argument is <namespace>/<app>, a bare app name, a package name, or
# <category>/<appKey>. A namespace alone is not a target.
[group('flux')]
[no-cd]
diff-cr *args="":
    #!/usr/bin/env fish
    argparse --ignore-unknown 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    cd "{{ GIT_ROOT }}/$CLUSTER"; or exit 1

    set -l APP ""
    if test (count $argv) -ge 1
        set APP $argv[1]
    end

    # AD-038: the external differ (module/mxc-diff) strips server-managed
    # bookkeeping keys (generation, resourceVersion, managedFields, uid,
    # creationTimestamp) from both inputs before comparing, so an empty diff
    # means clean. It colorizes only on a terminal and keeps kubectl's
    # exit-code contract (0 identical, 1 changed).
    set -gx KUBECTL_EXTERNAL_DIFF "{{ _module_dir }}/mxc-diff"

    # kubectl diff exit codes: 0 identical, 1 differences found, >1 real
    # error (unreachable API, bad context, RBAC denial). Errors must fail the
    # recipe loudly: the previous `2>/dev/null; or true` swallowed them, so a
    # broken kubeconfig looked exactly like a clean diff (silent success).
    function __kd
        set -l err (mktemp)
        kubectl diff --server-side --force-conflicts -f $argv[1] 2>$err
        set -l st $status
        if test $st -gt 1
            echo "❌ kubectl diff failed for $argv[1] (exit $st):" >&2
            cat $err >&2
            command rm -f $err
            exit 1
        end
        command rm -f $err
    end

    if test -z "$APP"
        # Root diff: same contract as apply. Read the manifests already
        # exported into .mxc/flux/apps; run `just mxc::export -d <cluster>` first
        # when the CUE model changed.
        if not test -d ".mxc/flux/apps"
            echo "❌ Error: No exported manifests in .mxc/flux/apps. Run 'just mxc::export -d \"$CLUSTER\"' first." >&2
            exit 1
        end

        echo "▶ 1. Diffing root Flux manifests via Server-Side Apply"
        __kd gotk-components.yaml
        __kd gotk-sync.yaml
        set -l app_files (find .mxc/flux/apps -type f \( -name "*.yaml" -o -name "*.yml" \) ! -name "kustomization.yaml" 2>/dev/null)
        if test (count $app_files) -gt 0
            echo "▶ 2. Diffing application manifests in .mxc/flux/apps via Server-Side Apply"
            for f in $app_files
                __kd "$f"
            end
        end
    else
        echo "▶ 1. Exporting app '$APP' from CUE"
        just mxc::export "$APP" --adapters flux -d "$CLUSTER"; or exit 1
        set -l app_dir (just -q mxc::flux::_payload-dir "$APP" -d "$CLUSTER"); or exit 1
        echo "▶ 2. Diffing manifests in $app_dir via Server-Side Apply"
        for f in (find "$app_dir" -maxdepth 1 -type f \( -name "*.yaml" -o -name "*.yml" \) ! -name "kustomization.yaml" 2>/dev/null)
            __kd "$f"
        end
    end

# Apply an app's BOOTSTRAP half directly (kubectl SSA), for the chicken-and-egg case:
# Flux cannot clone Git because a CNI/gateway change is still sitting in that same Git.
# Usage: just mxc::flux::apply-bootstrap infra/cilium
#
# Applies .mxc/flux/bootstrap/<ns>/<app>.yaml — the install half the adapter emits for
# apps that declare flux.installStage. Flux later reconciles the same objects; both
# stages run with force: true in gotk-sync.yaml, so the two managers cannot deadlock on
# field ownership.
[group('flux')]
[no-cd]
apply-bootstrap *args="":
    #!/usr/bin/env fish
    argparse --ignore-unknown 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    cd "{{ GIT_ROOT }}/$CLUSTER"; or exit 1
    set -l APP $argv[1]
    test -n "$APP"; or begin
        echo "usage: just mxc::flux::apply-bootstrap <category>/<appKey>" >&2
        exit 1
    end
    set -l resolved (just -q mxc::_app-resolve "$APP" -d "$CLUSTER"); or exit 1
    set -l rf (string split '|' -- "$resolved")
    set -l ns $rf[2]
    set -l name $rf[3]
    set -l file ".mxc/flux/bootstrap/$ns/$name.yaml"
    test -s "$file"; or begin
        echo "$file missing: export the app first (just mxc::export $APP)" >&2
        exit 1
    end
    echo "▶ kubectl apply --server-side --force-conflicts -f $file"
    kubectl apply --server-side --force-conflicts -f "$file"

# Reconcile the Flux core after a push: Git source first, then every stage.
# Usage: just mxc::flux::reconcile            (from the cluster directory)
#
# One annotation per object, which is what `flux reconcile` does under the hood.
# The source goes first, so each stage below pulls the new revision instead of
# re-applying the one it already holds.
#
# No stage list here. The stages are whatever the cluster has (`flux-system`,
# `flux-system-crds`), so a stage that is added, renamed or removed changes the
# loop, not this recipe. A hardcoded name went stale exactly once — the removed
# `flux-system-bootstrap` stage made this recipe fail with
#   Error from server (NotFound): kustomizations ... "flux-system-bootstrap" not found
[group('flux')]
[no-cd]
reconcile:
    kubectl -n flux-system annotate gitrepository/flux-system reconcile.fluxcd.io/requestedAt="$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite
    kubectl -n flux-system get kustomizations -o name | xargs -I{} kubectl -n flux-system annotate {} reconcile.fluxcd.io/requestedAt="$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite

# Reconcile one object, when a single resource is stuck.
# Usage: just mxc::flux::reconcile-object helmrelease/traefik zone-service
#        just mxc::flux::reconcile-object kustomization/flux-system flux-system
[group('flux')]
[no-cd]
reconcile-object kind ns="flux-system":
    kubectl -n {{ns}} annotate {{kind}} reconcile.fluxcd.io/requestedAt="$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite

# Patch one object's spec fields with a JSON patch (break-glass helper).
# Usage: just mxc::flux::patch <kind>/<name> <namespace> <spec.path>=<value>...
#   just mxc::flux::patch kustomization/flux-system flux-system spec.suspend=true
#   just mxc::flux::patch helmrelease/forgejo gitops \
#     spec.values.gitea.config.database=null
# Dots in the path become JSON-pointer slashes. Value `null` removes the
# path; true/false and integers become JSON literals, everything else is a
# string. See mxc-clusters/home/docs/BREAK_GLASS.md for the full runbook.
[group('flux')]
[no-cd]
patch kind ns +kv="":
    #!/usr/bin/env bash
    set -euo pipefail
    if [ "$#" -lt 3 ]; then
        echo "usage: just mxc::flux::patch <kind>/<name> <namespace> <spec.path>=<value>..." >&2
        exit 2
    fi
    kind="$1"; ns="$2"; shift 2
    patch="[]"
    for item in "$@"; do
        [ -z "$item" ] && continue
        key="${item%%=*}"
        raw="${item#*=}"
        if [ "$key" = "$item" ]; then
            echo "not a path=value pair: $item" >&2
            exit 2
        fi
        path="/${key//./\/}"
        case "$raw" in
            null)      entry="$(jq -cn --arg path "$path" '{op: "remove", path: $path}')" ;;
            true|false) entry="$(jq -cn --arg path "$path" --arg raw "$raw" '{op: "add", path: $path, value: ($raw == "true")}')" ;;
            *)
                if [[ "$raw" =~ ^-?[0-9]+$ ]]; then
                    entry="$(jq -cn --arg path "$path" --argjson raw "$raw" '{op: "add", path: $path, value: $raw}')"
                else
                    entry="$(jq -cn --arg path "$path" --arg raw "$raw" '{op: "add", path: $path, value: $raw}')"
                fi ;;
        esac
        patch="$(jq -cn --argjson acc "$patch" --argjson entry "$entry" '$acc + [$entry]')"
    done
    kubectl -n "$ns" patch "$kind" --type=json -p "$patch"

# Initialize Flux in cluster: Apply root Flux components and sync CRDs via SSA
# Usage: just mxc::flux::init [-d <cluster>]
# MXC_VERBOSE=1 shows the per-object kubectl lines.
[group('flux')]
[no-cd]
init *args="":
    #!/usr/bin/env fish
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    cd "{{ GIT_ROOT }}/$CLUSTER"; or exit 1

    test -f "kustomization.yaml"; or begin echo "❌ Error: Missing kustomization.yaml." >&2; exit 1; end

    echo "▶ Initializing Flux: Applying root manifests via Server-Side Apply"
    kubectl apply --server-side --force-conflicts -f gotk-components.yaml {{ _NO_VERBOSE }}; or exit 1
    kubectl apply --server-side --force-conflicts -f gotk-sync.yaml {{ _NO_VERBOSE }}; or exit 1
    echo "✓ Flux root manifests applied"

# Apply Flux root manifests and (optionally) one app via Server-Side Apply.
# Usage: just mxc::flux::apply [app] [--now] [-d <cluster>]
# Base (no flag): applies the root manifests, then the given app dir in
# .mxc/flux/apps (or every exported app). The app argument is <namespace>/<app>,
# or a bare app name when it is unique across namespaces. The manifests must
# be exported first (`just mxc::export [app] --adapters flux -d <cluster>`).
# --now: self-contained immediate deploy (AD-037 scope, merged from the old
# flux-push). It exports from the current CUE model first (public
# mxc::export), then applies; with an app it also asks helm-controller to
# reconcile the release immediately (non-fatal when the flux CLI is absent).
# Not for CI/CD: the GitOps path is export -> commit -> push -> Flux
# reconciliation. Per-object `kubectl apply` lines are hidden by default;
# MXC_VERBOSE=1 shows them.
[group('flux')]
[no-cd]
apply *args="":
    #!/usr/bin/env fish
    # Cluster selection: -d/--dest flag, else MXC_TARGET env, else cwd (must contain mxc.cue).
    set -l raw (string split -n ' ' -- "{{ args }}")
    argparse --ignore-unknown 'd/dest=' 'n/now' -- $raw; or exit 1
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    cd "{{ GIT_ROOT }}/$CLUSTER"; or exit 1

    set -l APP ""
    if test (count $argv) -ge 1
        set APP $argv[1]
    end
    set -l NOW 0
    if set -q _flag_now
        set NOW 1
    end

    test -f "kustomization.yaml"; or begin echo "❌ Error: Missing kustomization.yaml." >&2; exit 1; end

    if test $NOW -eq 1
        # Self-contained immediate deploy: export fresh from the CUE model first.
        if test -n "$APP"
            echo "▶ 1. Applying root Flux manifests via Server-Side Apply"
            just mxc::flux::init -d "$CLUSTER"; or exit 1
            echo "▶ 2. Exporting app '$APP' from CUE"
            # $APP is a MODEL selector — <category>/<appKey>, bare <appKey>, or
            # <appName> — never the payload path form <ns>/<appName> (that form
            # fails the strict resolver: sys/traefik-sys is infra/traefik-sys).
            just mxc::export "$APP" --adapters flux -d "$CLUSTER"; or exit 1
            # The exported app lives at .mxc/flux/apps/<ns>/<appName>; resolve the
            # directory through the app index: the payload path is
            # <namespace>/<appName>, and two instances can share an appName
            # (sys/traefik and zone-service/traefik), so the namespace must come
            # from the model, never from a directory-name search.
            set -l resolved (just -q mxc::_app-resolve "$APP" -d "$CLUSTER"); or exit 1
            set -l rf (string split '|' -- "$resolved")
            set -l app_ns (just -q mxc::_app-ns $rf[1] $rf[2] -d "$CLUSTER")
            set -l app_name $rf[3]
            if test -z "$app_ns"; or not test -d ".mxc/flux/apps/$app_ns/$app_name"
                echo "❌ Error: App '$APP' has no exported payload at .mxc/flux/apps/<ns>/$app_name. Available targets in .mxc/flux/apps:" >&2
                find .mxc/flux/apps -mindepth 2 -maxdepth 2 -type d 2>/dev/null | string replace ".mxc/flux/apps/" "  - " >&2
                exit 1
            end
            set -l matches ".mxc/flux/apps/$app_ns/$app_name"

            # AD-045: the app's namespace-scoped shared documents (the
            # Namespace, the chart HelmRepositories) live NEXT TO the app
            # dir. A single-app apply must carry them too: without the
            # HelmRepository helm-controller has no chart source and the
            # release never upgrades.
            set -l ns_files (find ".mxc/flux/apps/$app_ns" -maxdepth 1 -type f \( -name "namespaces.yaml" -o -name "helmrepo-*.yaml" \) 2>/dev/null)
            if test (count $ns_files) -gt 0
                echo "▶ 3. Applying shared namespace documents for '$app_ns' via Server-Side Apply"
                for f in $ns_files
                    kubectl apply --server-side --force-conflicts -f "$f" {{ _NO_VERBOSE }}; or exit 1
                end
            end

            echo "▶ 4. Applying manifests in $matches[1] via Server-Side Apply"
            for f in (find "$matches[1]" -maxdepth 1 -type f \( -name "*.yaml" -o -name "*.yml" \) ! -name "kustomization.yaml" 2>/dev/null)
                kubectl apply --server-side --force-conflicts -f "$f" {{ _NO_VERBOSE }}; or exit 1
            end
            echo "✓ App manifests applied from $matches[1]"

            # Ask the reconciler to pick the release up now instead of waiting
            # for the interval. Non-fatal: a missing flux binary or a suspended
            # release must not fail the apply that already succeeded.
            if type -q flux
                echo "▶ 5. Triggering helm-controller reconcile for $app_ns/$app_name"
                # The reconcile prints its own progress for the source chain,
                # but the final HelmRelease wait runs silent for minutes while
                # helm-controller applies the chart. Run the trigger in the
                # background and poll the release and its workload with a
                # visible status line until Ready or the bound.
                set -l rec_out (mktemp)
                flux reconcile helmrelease "$app_name" -n "$app_ns" --with-source >$rec_out 2>&1 &
                set -l rec_pid $last_pid
                set -l waited 0
                set -l bound 300
                set -l ready ""
                while test $waited -lt $bound
                    set ready (kubectl get helmrelease "$app_name" -n "$app_ns" -o 'jsonpath={.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
                    set -l dep (kubectl get deploy -n "$app_ns" -l "app.kubernetes.io/instance=$app_name" --no-headers 2>/dev/null | string collect | string trim)
                    if test -z "$dep"
                        set dep "(workload not created yet)"
                    end
                    echo "  ◎ $waited s — HelmRelease Ready=$ready — $dep"
                    if test "$ready" = "True"
                        break
                    end
                    sleep 5
                    set waited (math $waited + 5)
                end
                if test "$ready" = "True"
                    echo "✓ $app_ns/$app_name is Ready"
                else
                    echo "⚠ HelmRelease not Ready after $bound seconds. Last reconcile output:" >&2
                    cat $rec_out >&2
                    echo "  Track it with: flux get helmrelease $app_name -n $app_ns; flux events --for HelmRelease/$app_name -n $app_ns" >&2
                end
                kill $rec_pid 2>/dev/null; or true
                command rm -f $rec_out
            else
                echo "ℹ flux CLI not found; helm-controller will reconcile on its interval."
            end
        else
            echo "▶ 1. Exporting all apps from CUE"
            just mxc::export --adapters flux -d "$CLUSTER"; or exit 1
            echo "▶ 2. Applying root Flux manifests via Server-Side Apply"
            just mxc::flux::init -d "$CLUSTER"; or exit 1
            if test -d ".mxc/flux/apps"
                set -l app_files (find .mxc/flux/apps -type f \( -name "*.yaml" -o -name "*.yml" \) ! -name "kustomization.yaml" 2>/dev/null)
                if test (count $app_files) -gt 0
                    echo "▶ 3. Applying application manifests from .mxc/flux/apps via Server-Side Apply"
                    for f in $app_files
                        kubectl apply --server-side --force-conflicts -f "$f" {{ _NO_VERBOSE }}; or exit 1
                    end
                    echo "✓ Application manifests applied"
                end
            end
        end
    else
        echo "▶ Applying Flux root manifests via Server-Side Apply"
        just mxc::flux::init -d "$CLUSTER"; or exit 1

        if test -n "$APP"
            # Selector first, path second. The model decides identity
            # (<category>/<appKey>, <appKey>, <appName>); its namespace decides
            # the payload directory, because two instances can share an appName
            # (sys/traefik and zone-service/traefik).
            set -l app_dir ""
            set -l app_ns ""
            set -l resolved (just -q mxc::_app-resolve "$APP" -d "$CLUSTER" 2>/dev/null)
            if test -n "$resolved"
                set -l rf (string split '|' -- "$resolved")
                set app_ns (just -q mxc::_app-ns $rf[1] $rf[2] -d "$CLUSTER")
                if test -n "$app_ns"; and test -d ".mxc/flux/apps/$app_ns/$rf[3]"
                    set app_dir ".mxc/flux/apps/$app_ns/$rf[3]"
                end
            end
            if test -z "$app_dir"; and test -d ".mxc/flux/apps/$APP"
                set app_dir ".mxc/flux/apps/$APP"
                set app_ns (path basename (path dirname "$app_dir"))
            end
            if test -z "$app_dir"
                echo "❌ Error: App '$APP' has no exported payload. Run 'just mxc::export --adapters flux -d \"$CLUSTER\"' first. Available targets in .mxc/flux/apps:" >&2
                find .mxc/flux/apps -mindepth 2 -maxdepth 2 -type d 2>/dev/null | string replace ".mxc/flux/apps/" "  - " >&2
                exit 1
            end
            # AD-045: carry the ns-level shared documents (Namespace, chart
            # HelmRepositories) with a single-app apply.
            set -l ns_files (find ".mxc/flux/apps/$app_ns" -maxdepth 1 -type f \( -name "namespaces.yaml" -o -name "helmrepo-*.yaml" \) 2>/dev/null)
            if test (count $ns_files) -gt 0
                echo "▶ Applying shared namespace documents for '$app_ns' via Server-Side Apply"
                for f in $ns_files
                    kubectl apply --server-side --force-conflicts -f "$f" {{ _NO_VERBOSE }}; or exit 1
                end
            end
            echo "▶ Applying manifests in $app_dir via Server-Side Apply"
            for f in (find "$app_dir" -maxdepth 1 -type f \( -name "*.yaml" -o -name "*.yml" \) ! -name "kustomization.yaml" 2>/dev/null)
                kubectl apply --server-side --force-conflicts -f "$f" {{ _NO_VERBOSE }}; or exit 1
            end
            echo "✓ App manifests applied from $app_dir"
        else if test -d ".mxc/flux/apps"
            set -l app_files (find .mxc/flux/apps -type f \( -name "*.yaml" -o -name "*.yml" \) ! -name "kustomization.yaml" 2>/dev/null)
            if test (count $app_files) -gt 0
                echo "▶ Applying application manifests from .mxc/flux/apps via Server-Side Apply"
                for f in $app_files
                    kubectl apply --server-side --force-conflicts -f "$f" {{ _NO_VERBOSE }}; or exit 1
                end
                echo "✓ Application manifests applied"
            end
        end
    end
# Package and push an individual application Flux resource as an OCI artifact
# Usage: just mxc::flux::release [app] [tag] [registry] [-d <cluster>]
[group('flux')]
[no-cd]
release *args="":
    #!/usr/bin/env fish
    # Cluster selection: -d/--dest flag, else MXC_TARGET env, else cwd (must contain mxc.cue).
    set -l raw (string split -n ' ' -- "{{ args }}")
    argparse --ignore-unknown 'd/dest=' -- $raw; or exit 1
    set -l CLUSTER (just -q mxc::_cluster-root {{ args }}); or exit 1
    cd "{{ GIT_ROOT }}/$CLUSTER"; or exit 1

    set -l APP "jellyfin"
    if test (count $argv) -ge 1
        set APP $argv[1]
    end
    set -l TAG "latest"
    if test (count $argv) -ge 2
        set TAG $argv[2]
    end
    set -l REGISTRY "harbor.int.apealive.net/gitops"
    if test (count $argv) -ge 3
        set REGISTRY $argv[3]
    end

    echo "▶ 1. Exporting Flux manifests"
    just mxc::export --adapters flux -d "$CLUSTER"
    set -l app_dir (find ".mxc/flux/apps" -mindepth 2 -maxdepth 2 -type d -name "$APP" 2>/dev/null | head -1)
    if test -z "$app_dir"
        echo "❌ Error: App directory for '$APP' not found! Available apps in $CLUSTER/.mxc/flux/apps:"
        find ".mxc/flux/apps" -mindepth 2 -maxdepth 2 -type d 2>/dev/null | string replace ".mxc/flux/apps/" "  - "
        exit 1
    end
    set -l cluster_name (basename "$CLUSTER")
    set -l artifact_url "oci://$REGISTRY/$cluster_name/$APP:$TAG"
    echo "▶ 2. Packaging and pushing OCI artifact to $artifact_url"
    set -l git_source (git config --get remote.origin.url 2>/dev/null; or echo "https://github.com/epcim/gitops-infra")
    set -l git_rev (git rev-parse HEAD 2>/dev/null; or echo "unknown")
    set -l git_branch (git branch --show-current 2>/dev/null; or echo "main")
    flux push artifact "$artifact_url" \
        --path="$app_dir" \
        --source="$git_source" \
        --revision="$git_branch@sha1:$git_rev"
    echo "✓ Successfully pushed OCI artifact: $artifact_url"

# Show health and reconciliation status of the Flux ecosystem and deployments.
# Bash, delivered inline in the justfile (repo rule — no loose script files).
# The old inline fish version fought cross-platform quirks (BSD vs GNU cut
# differences, tput cols coming up empty under just, fish test dropping
# empty-string args, empty-list variable erasure); plain bash + awk is
# deterministic on macOS and Linux. Prefers the flux CLI and falls back to
# kubectl per section; the health section condenses flux check to
# failures-only (a single ✔ summary line when everything passes); prints every report's underlying command(s) as '$ '
# prompt-style examples so they can be rerun individually (see the
# DRILL-DOWN footer); clips tables to the terminal width (clip, never wrap;
# 160-column fallback when no width is resolvable).
# --logs streams the flux controller logs (stern first, then kubectl logs).
# Usage: just mxc::flux::status [--logs]
[group('flux')]
[no-cd]
status *args="":
    #!/usr/bin/env bash
    # Module sets `positional-arguments := true`, so args normally arrive as
    # bash positionals ($@); the interpolation fallback covers older just.
    [ $# -gt 0 ] || set -- {{ args }}

    # Width: clip table lines to the terminal. Deterministic resolution with
    # a fixed fallback: COLUMNS -> tput cols -> 160. Non-numeric or absurd
    # (<40) -> 160; a genuinely narrow terminal clips at its real width.
    # No variable can silently vanish here (that was the fish bug class).
    cols="${COLUMNS:-}"
    [ -n "$cols" ] || cols=$(tput cols 2>/dev/null)
    case "$cols" in ''|*[!0-9]*) cols=160 ;; esac
    [ "$cols" -ge 40 ] || cols=160

    # clip: clip stdin lines to $cols. fit: run a report, clip it, keep its
    # own exit status (so `||` fallback chains work).
    clip() { awk -v c="$cols" 'length($0) > c { $0 = substr($0, 1, c) } { print }'; }
    fit()  { "$@" | clip; return "${PIPESTATUS[0]}"; }
    rule()    { printf '%s\n' "============================================================================"; }
    section() { rule; printf '▶ %s\n' "$1"; rule; }

    # --logs: stream the flux controller logs (stern first, then kubectl).
    LOGS=0
    for arg in "$@"; do
        case "$arg" in --logs|-l) LOGS=1 ;; esac
    done
    if [ "$LOGS" = 1 ]; then
        echo '$ stern -n flux-system -l app.kubernetes.io/part-of=flux --tail 100'
        echo '$ kubectl logs -f -n flux-system -l app.kubernetes.io/part-of=flux --tail=100'
        if command -v stern >/dev/null 2>&1; then
            exec stern -n flux-system -l app.kubernetes.io/part-of=flux --tail 100
        elif command -v kubectl >/dev/null 2>&1; then
            exec kubectl logs -f -n flux-system -l app.kubernetes.io/part-of=flux --tail=100 --max-log-requests=10
        fi
        echo "❌ Error: --logs needs stern or kubectl; neither is installed." >&2
        exit 1
    fi

    command -v flux >/dev/null 2>&1 && FLUX=1 || FLUX=0
    command -v kubectl >/dev/null 2>&1 && KUBECTL=1 || KUBECTL=0
    if [ "$FLUX" = 0 ] && [ "$KUBECTL" = 0 ]; then
        echo "❌ Error: neither flux nor kubectl found in PATH; nothing to report." >&2
        exit 1
    fi

    section "FLUX HEALTH (flux check — failures only)"
    echo '$ flux check | grep ✗     # failures only; bare flux check = full report'
    if [ "$FLUX" = 1 ]; then
        if out=$(flux check 2>&1); then
            echo "✔ flux check: all checks passed (prerequisites, controllers, CRDs)"
        else
            fails=$(printf '%s\n' "$out" | grep '✗')
            if [ -n "$fails" ]; then
                printf '%s\n' "$fails" | clip
            else
                printf '%s\n' "$out" | clip   # unexpected shape: show raw, never swallow
            fi
            fit kubectl get pods -n flux-system
        fi
    else
        fit kubectl get pods -n flux-system
    fi
    echo

    section "SOURCES (GitRepositories)"
    echo '$ flux get sources git -A | kubectl get gitrepositories -A'
    if [ "$FLUX" = 1 ]; then
        fit flux get sources git -A || fit kubectl get gitrepositories -A
    else
        fit kubectl get gitrepositories -A
    fi
    echo

    section "WORKLOADS (Kustomizations — gitops manifests)"
    echo '$ flux get kustomizations -A | kubectl get kustomizations -A'
    if [ "$FLUX" = 1 ]; then
        fit flux get kustomizations -A || fit kubectl get kustomizations -A
    else
        fit kubectl get kustomizations -A
    fi
    echo

    section "WORKLOADS (HelmReleases — helm charts)"
    echo '$ flux get helmreleases -A | kubectl get helmreleases -A'
    if [ "$FLUX" = 1 ]; then
        fit flux get helmreleases -A || fit kubectl get helmreleases -A
    else
        fit kubectl get helmreleases -A 2>/dev/null || echo "No HelmReleases found."
    fi
    echo

    section "DRILL-DOWN (per-app commands — run these yourself)"
    echo '$ flux get helmrelease <name> -n <ns>                    # one HelmRelease report'
    echo '$ flux get kustomization <name> -n <ns>                  # one Kustomization report'
    echo '$ kubectl describe helmrelease <name> -n <ns>           # full detail + events'
    echo '$ flux events --for HelmRelease/<name> -n <ns>           # recent reconcile events'
    echo '$ flux reconcile helmrelease <name> -n <ns> --with-source  # trigger one app now'
    echo '$ just mxc::flux::diff <app>                             # local-change preview'
