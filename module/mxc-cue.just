# CUE engine recipes, mounted by mxc.just as the nested mxc::cue:: module.
# Scope: the CUE LANGUAGE only — formatting, validation, and the render bridge
# that binds a plane to a cluster package through a temporary overlay. MXC
# model surface (catalog views, export, app resolution) stays in mxc.just.
# Call the recipes directly: just mxc::cue::<recipe>.

set quiet := true
# Pass recipe arguments to shebang scripts as real positional arguments.
set positional-arguments := true

# MXC_DIR is the base directory of this MXC setup (where this file lives).
MXC_DIR := source_dir()
# GIT_ROOT is the real git repository root: env override, else the parent of
# the mxc checkout (module/ is one level below the checkout root).
GIT_ROOT := env_var_or_default("GIT_ROOT", MXC_DIR / "../..")
TARGET := env('MXC_TARGET', '')

# Format all CUE files in repository / target
# Usage: just mxc::cue::fmt [path]
[group('cue')]
fmt path="":
    #!/usr/bin/env bash
    target="${1:-.}"
    echo "▶ Formatting CUE files in $target..."
    find "$target" -name "*.cue" -not -path '*/.git/*' -not -path '*/cue.mod/pkg/*' -exec cue fmt {} +
    echo "✓ CUE files formatted."

# Run CUE schema validation (cue vet) against MXC rules
# Usage: just mxc::cue::vet [-d/--dest <cluster>] [cue args...]
#   Cluster: -d/--dest flag > MXC_TARGET env > cluster dir in the cwd.
#   Leftover positionals pass through to cue vet as file/package arguments.
[group('cue')]
[no-cd]
vet *args="":
    #!/usr/bin/env fish
    argparse --ignore-unknown 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l DEST "{{ TARGET }}"
    if set -q _flag_d
        set DEST $_flag_d
    else if test -z "$DEST"; or test "$DEST" = "."
        set DEST (just -q mxc::_resolve-cluster ""); or exit 1
    end
    cd "{{ GIT_ROOT }}/$DEST"; or exit 1
    cue vet ./... -c=false $argv

# Render an adapter expression through a generated lazy binding.
#
# The cluster package stays domain-only (`mxc.cue` + `apps-*.cue`). This helper
# writes a temporary `zz_<plane>.cue` overlay into a STAGED copy of the cluster
# package, evaluates the expression with the adapter loaded, and removes the
# stage on success and on failure. The cluster directory is never written to.
#
# Legacy clusters that still define an inline `adapters:` block are exported
# directly, without an overlay, so both layouts keep working.
#
# Single validation site for plane selection (AD-041): not vendored and
# vendored-but-deferred (no #Bind) fail closed here with accurate messages.
#
# Usage:
#   just mxc::cue::render --dest <cluster> --plane <plane> --expr <expr>
#                         [--sel <app|category/app>] [--fmt yaml|json]
#                         [--mode export|eval] [--chain '<cue list expr>']
#                         [--pkg <import-path>]
#
# Named flags only. To add behaviour, add a flag; do not add another positional
# index. Parse with fish argparse so call sites stay readable and quoting-safe.
[group('cue')]
[no-cd]
render *args="":
    #!/usr/bin/env fish
    argparse --ignore-unknown 'd/dest=' 'p/plane=' 'e/expr=' 's/sel=' 'f/fmt=' 'm/mode=' 'c/chain=' 'P/pkg=' -- $argv
    or return 1
    set -l DEST "$_flag_d"
    set -l PLANE "$_flag_p"
    set -l EXPR "$_flag_e"
    set -l SEL "-"
    if set -q _flag_s
        set SEL "$_flag_s"
    end
    set -l FMT yaml
    if set -q _flag_f
        set FMT "$_flag_f"
    end
    set -l MODE export
    if set -q _flag_m
        set MODE "$_flag_m"
    end

    # Resolve the cluster root: absolute, or relative to GIT_ROOT.
    set -l ROOT ""
    if string match -q '/*' -- "$DEST"
        set ROOT "$DEST"
    else
        set ROOT "{{ GIT_ROOT }}/$DEST"
    end
    if not test -f "$ROOT/mxc.cue"
        echo "✗ Not an MXC cluster directory: $ROOT (no mxc.cue)" >&2
        return 1
    end
    # Normalize (GIT_ROOT can carry a "mxc/.." segment) so every message and
    # path built from ROOT is clean.
    set ROOT (realpath "$ROOT")

    # Legacy clusters bind the adapter inline as `<plane>: <pkg>.#Projection`
    # inside an `adapters:` block. AD-029 clusters bind only custom planes
    # (servicecard, app-local renderers) and still need the generated overlay,
    # so the test is plane-specific: an inline `adapters:` block alone is not
    # enough.
    set -l LEGACY 0
    for f in "$ROOT"/*.cue
        if not test -f "$f"
            continue
        end
        if string match -q '*zz_*' -- "$f"
            continue
        end
        if grep -qs -m1 "^[[:space:]]*$PLANE:[[:space:]]*.*#Projection" "$f"
            set LEGACY 1
            break
        end
    end
    if test $LEGACY -eq 1
        env -C "$ROOT" cue $MODE -e "$EXPR" --out "$FMT"
        return $status
    end

    # Detect the cluster package name from mxc.cue.
    set -l PKG (string replace -rf '^package[[:space:]]+([A-Za-z0-9_]+).*' '$1' (grep -m1 '^package ' "$ROOT/mxc.cue" | string trim))
    if test -z "$PKG"
        set PKG mxc
    end

    # The plane package must provide #Bind. A plane may declare #Bind in any
    # file of its package (servicecard keeps it in projection.cue), so look for
    # the definition, not for a bind.cue filename.
    #
    # An explicit --pkg names a package outside the module (app-local renderer,
    # for example mxc.app/homarr). That path is not under cue.mod/pkg, so the
    # export itself is the gate: a missing #Bind fails with a clear CUE error.
    #
    # Single validation site for plane selection (AD-041): not vendored and
    # vendored-but-deferred are different failures; a selectable plane is the
    # built-in deployer flux, or a vendored package that declares #Bind.
    function _planes --argument-names list_root
        echo "  Built-in deployer plane: flux" >&2
        set -l planes
        for d in "$list_root"/cue.mod/pkg/github.com/epcim/mxc/adapters/*
            test -d "$d"; and grep -rqs -m1 '#Bind:' "$d"; and set -a planes (path basename "$d")
        end
        if test (count $planes) -gt 0
            echo "  Vendored renderer planes (declare #Bind): "(string join ', ' $planes) >&2
        end
    end
    if not set -q _flag_pkg
        set -l PLANE_DIR "$ROOT/cue.mod/pkg/github.com/epcim/mxc/adapters/$PLANE"
        if not test -d "$PLANE_DIR"
            echo "❌ Error: plane '$PLANE' is not vendored for '$ROOT' (expected cue.mod/pkg/github.com/epcim/mxc/adapters/$PLANE)." >&2
            echo "  Run vendir sync in the cluster to refresh the vendored mxc module." >&2
            _planes "$ROOT"
            return 1
        end
        if not grep -rqs -m1 '#Bind:' "$PLANE_DIR"
            echo "❌ Error: plane '$PLANE' is vendored but declares no #Bind; the plane is deferred and not selectable (AD-041)." >&2
            _planes "$ROOT"
            return 1
        end
    end

    # Render against a staged copy of the package. The overlay is a real file in
    # the stage, never in the cluster directory: `mxc::export --chunk --jobs N`
    # runs several renders over ONE package directory, and an overlay that
    # appears and disappears while a sibling loads that directory fails the
    # sibling with
    #   import failed: stat .../zz_flux.<pid>.cue: no such file or directory
    # A private directory per render removes the race. Every earlier fix judged
    # another process's overlay (by age, then by pid) and so killed live renders.
    # Each entry is a symlink back to the cluster, so the package is the same one
    # and module-internal imports (mxc.app, category packages) still resolve
    # against the cluster's own cue.mod.
    set -l STAGE (mktemp -d)
    or return 1
    # The glob skips dotted entries (.mxc, .build, .temp, .envrc), which a render
    # never reads. zz_*.cue is a leftover of an in-tree render; ignore it.
    for entry in "$ROOT"/*
        if string match -q '*/zz_*.cue' -- "$entry"
            continue
        end
        ln -s "$entry" "$STAGE/"(path basename -- "$entry")
    end

    # AD-031 R2 bake: fold the ancestor defaults chain in a SEPARATE cue
    # process and inject the result as concrete data. Folding inside the
    # export costs seconds per app (a derived value unified into #Defaults
    # re-walks the schema for every consumer); a literal costs one extra
    # invocation and keeps the per-app cost at the pre-fold baseline.
    #
    # --chain takes a CUE expression for the ancestor list, root first, for
    # example '[rootDefaults, siteDefaults]'. The cluster's own defaults is
    # appended as the leaf. The cluster must declare defaults.
    set -l CHAIN ""
    if set -q _flag_c
        set CHAIN "$_flag_c"
    end
    set -l CHAIN_EXPR "$STAGE/zz_chain.$fish_pid.cue"
    set -l CHAIN_OVERLAY "$STAGE/zz_defaults.$fish_pid.cue"
    set -l CLUSTER_EXPR "_cluster"
    if test -n "$CHAIN"; and test "$PLANE" = flux
        printf 'package %s\n\nimport (\n\t"list"\n\t_schema "github.com/epcim/mxc/schema"\n)\n\nmxcBakedDefaults: (_schema.#FoldDefaults & {\n\t"chain":       list.Concat([%s, [cluster.defaults]])\n\t"appendPaths": _schema.#DefaultsListAppend\n}).out\n' "$PKG" "$CHAIN" > "$CHAIN_EXPR"
        # string collect keeps the multi-line CUE output as ONE value: fish
        # splits command substitution on newlines otherwise.
        set -l baked (env -C "$STAGE" cue export -e 'mxcBakedDefaults' --out cue 2>/dev/null | string collect)
        set -l bake_rc $pipestatus[1]
        rm -f "$CHAIN_EXPR"
        if test $bake_rc -ne 0; or test -z "$baked"
            echo "✗ Cannot fold the defaults chain: $CHAIN" >&2
            echo "  The cluster must declare defaults and the expression must produce a list." >&2
            rm -rf "$STAGE"
            return 1
        end
        printf 'package %s\n\n// Generated by mxc::cue::render. Concrete folded node defaults (AD-031 R2).\n_bakedDefaults: {\n%s\n}\n' "$PKG" "$baked" > "$CHAIN_OVERLAY"
        set CLUSTER_EXPR "_cluster & {defaults: _bakedDefaults}"
    end

    # Import path of the plane package. Default: the reusable MXC adapter
    # directory. --pkg selects an app-local renderer package instead.
    set -l PLANE_PKG "github.com/epcim/mxc/adapters/$PLANE"
    if set -q _flag_pkg
        set PLANE_PKG "$_flag_pkg"
    end

    set -l OVERLAY "$STAGE/zz_$PLANE.$fish_pid.cue"
    set -l SEL_LINE ""
    if test "$SEL" != "-"; and test -n "$SEL"; and test "$PLANE" = flux
        set SEL_LINE ", appFilter: \"$SEL\""
    end
    # The binding lives under a PER-PROCESS field, never under the shared name
    # `adapters`. Several renders run at once (mxc::export --chunk --jobs N), and a
    # top-level `adapters:` in each overlay made them unify with each other:
    #   adapters.flux._filter: 2 errors in empty disjunction
    # because every overlay sees the others' appFilter.
    set -l RID "_zz$fish_pid"
    begin
        echo "package $PKG"
        echo
        echo "import \"$PLANE_PKG\""
        echo
        echo "let _plane = $PLANE"
        echo "let _cluster = cluster"
        echo "$RID: (_plane.#Bind & {cluster: $CLUSTER_EXPR$SEL_LINE}).adapters"
    end > "$OVERLAY"

    # Rewrite the caller's expression onto that private field: `adapters.x` ->
    # `_zz<pid>.x`.
    set -l EXPR_LOCAL (string replace 'adapters.' "$RID." -- $EXPR)
    env -C "$STAGE" cue $MODE -e "$EXPR_LOCAL" --out "$FMT"
    set -l RC $status
    rm -rf "$STAGE"
    return $RC
