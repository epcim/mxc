# OUTDATED / BACKUP - kluctl-era pipeline (pre-AD-041).
#
# This file is NOT loaded by the just module (no `mod?` include). The recipes
# below were removed from mxc.just by the AD-041 unified-export change and are
# kept byte-exact as reference for the future kluctl plane re-incarnation
# (AD-041 deferred item 4). When kluctl returns, it returns through the plane
# system (#Bind + output.apps contract + its own applicability predicate),
# never by re-including this file as-is.
#
# Retired recipes: _export, _ensure-vars, build, build-kluctl,
# build-kustomize, build-helm, diff, diff-kluctl, diff-kustomize, diff-helm,
# run, run-kluctl, run-kustomize, run-helm, _run-dispatch, deploy, apply,
# export-argocd (covered by: just mxc::export -e adapters.argocd.output).
#
# Extracted from module/mxc.just on 2026-11-19 (lines 109-158, 328-347,
# 865-975, 977-1233, 1814-1839 of the pre-change file).

# ============================================================================
# STAGE 1: EXPORT & MODEL COMPILATION
# ============================================================================

# Internal export helper to write vars.yml
# Usage: just mxc::_export [dest] [expr] [-d/--dest <cluster>]
[group('kluctl')]
[no-cd]
_export dest=TARGET expr="mxc_vars" *args="":
    #!/usr/bin/env fish
    # Cluster selection: positional dest (back-compat), else the -d/--dest flag.
    set -l raw "{{ dest }}" "{{ expr }}" (string split -n ' ' -- "{{ args }}")
    argparse --ignore-unknown 'd/dest=' -- $raw; or exit 1
    # Positional tokens only: a flag value that just bound to dest/expr is not positional.
    set -l pos
    for p in $argv
        if not string match -q -- "-*" "$p"
            set -a pos "$p"
        end
    end
    set -l DEST "{{ TARGET }}"
    if set -q _flag_d
        set DEST $_flag_d
    else if test (count $pos) -ge 1
        set DEST $pos[1]
    end
    set -l EXPR "mxc_vars"
    if test (count $pos) -ge 2
        set EXPR $pos[2]
    end
    mkdir -p {{ BUILD_DIR }}/$DEST
    set -l tmp_out "{{ BUILD_DIR }}/$DEST/vars.yml.tmp"
    set -l final_out "{{ BUILD_DIR }}/$DEST/vars.yml"
    set -l target_out "$DEST/vars.yml"

    if not env -C $DEST cue export -e "$EXPR" --out yaml > $tmp_out
        rm -f $tmp_out
        echo "✗ CUE export failed for $DEST (expression: $EXPR). Aborting." >&2
        exit 1
    end

    if not test -s $tmp_out
        rm -f $tmp_out
        echo "✗ CUE export produced an empty vars.yml for $DEST. Aborting." >&2
        exit 1
    end

    mv $tmp_out $final_out
    cp $final_out $target_out
    echo "✓ Exported parameters to $target_out"
# Reuse an existing non-empty vars.yml, or export it when it is missing.
# Usage: just mxc::_ensure-vars [dest] [-d/--dest <cluster>]
[group('kluctl')]
[no-cd]
_ensure-vars dest=TARGET *args="":
    #!/usr/bin/env fish
    # Cluster selection: positional dest (back-compat), else the -d/--dest flag.
    set -l raw "{{ dest }}" (string split -n ' ' -- "{{ args }}")
    argparse --ignore-unknown 'd/dest=' -- $raw; or exit 1
    set -l DEST "{{ TARGET }}"
    if set -q _flag_d
        set DEST $_flag_d
    else if test (count $argv) -ge 1
        set DEST $argv[1]
    end
    if not test -s "$DEST/vars.yml"
        just -q mxc::_export "$DEST"
    else
        printf 'ℹ Reusing existing %s/vars.yml\n' "$DEST"
    end
# ============================================================================
# STAGE 2: BUILD (OFFLINE MANIFEST RENDERING)
# ============================================================================

# Build manifests using Kluctl engine
# Usage: just mxc::build-kluctl [dest] [-t <tag>] [-d/--dest <cluster>]
[group('mxc-adapters')]
[no-cd]
build-kluctl dest=TARGET *args="":
    #!/usr/bin/env fish
    mkdir -p {{ BUILD_DIR }}
    # Cluster selection: positional dest (back-compat), else the -d/--dest flag.
    set -l raw_args "{{ dest }}" (string split -n ' ' -- "{{ args }}")
    argparse --ignore-unknown 't/include-tag=+' 'exclude-tag=+' 'd/dest=' -- $raw_args; or exit 1
    set -l DEST "{{ TARGET }}"
    set -l extra_args $argv
    if set -q _flag_d
        set DEST $_flag_d
        # Drop a leftover positional dest when the flag was also given.
        if test (count $extra_args) -ge 1; and not string match -q -- "-*" "$extra_args[1]"
            set extra_args $extra_args[2..-1]
        end
    else if test (count $extra_args) -ge 1
        set DEST $extra_args[1]
        set extra_args $extra_args[2..-1]
    end
    set -l kluctl_args
    for t in $_flag_t
        set -a kluctl_args "--include-tag" $t
    end
    for e in $_flag_exclude_tag
        set -a kluctl_args "--exclude-tag" $e
    end
    for extra in $extra_args
        set -a kluctl_args $extra
    end
    set -l command_args kluctl render -t $DEST --offline-kubernetes --render-output-dir {{ BUILD_DIR }} $kluctl_args
    if set -q DEBUG; and test "$DEBUG" = "1"
        echo "▶ Running: "(string join ' ' -- (string escape -- $command_args))
    end
    command $command_args

# Build manifests using Kustomize adapter
[group('mxc-adapters')]
[no-cd]
build-kustomize app dest=TARGET:
    #!/usr/bin/env fish
    rm -rf {{ BUILD_DIR }}/kustomize/{{ app }}
    mkdir -p {{ BUILD_DIR }}/kustomize/{{ app }}
    just -q mxc::_render --dest "{{ dest }}" --plane kustomize --expr "adapters.kustomize.output.apps.\"{{ app }}\".kustomize" > {{ BUILD_DIR }}/kustomize/{{ app }}/kustomization.yaml 2>/dev/null || true
    just -q mxc::_render --dest "{{ dest }}" --plane kustomize --expr "adapters.kustomize.output.apps.\"{{ app }}\".overlays" > {{ BUILD_DIR }}/kustomize/{{ app }}/mxc-overlays.yaml 2>/dev/null || true

# Build values using Helm adapter
[group('mxc-adapters')]
[no-cd]
build-helm app dest=TARGET:
    #!/usr/bin/env fish
    rm -rf {{ BUILD_DIR }}/helm/{{ app }}
    mkdir -p {{ BUILD_DIR }}/helm/{{ app }}
    just -q mxc::_render --dest "{{ dest }}" --plane helm --expr "adapters.helm.output.apps.\"{{ app }}\"" > {{ BUILD_DIR }}/helm/{{ app }}/app.yaml
    just -q mxc::_render --dest "{{ dest }}" --plane helm --expr "adapters.helm.output.apps.\"{{ app }}\".values" > {{ BUILD_DIR }}/helm/{{ app }}/values.yaml 2>/dev/null || true

# High-level build dispatcher
[group('kluctl')]
[no-cd]
build *args="":
    #!/usr/bin/env fish
    set -l raw_args (string split -n ' ' -- "{{ args }}")
    set -l dest "{{ TARGET }}"
    set -l extra_tags
    argparse --ignore-unknown 't/include-tag=+' 'exclude-tag=+' 'd/dest=' -- $raw_args 2>/dev/null
    if set -q _flag_d
        set dest $_flag_d
    end
    for pos in $argv
        if test -d "$pos" -o -d "{{ GIT_ROOT }}/$pos"
            set dest $pos
        else if not string match -q -- "-*" "$pos"
            # Extract app name if passed as cluster.apps.name or apps.name or name
            set -l app_tag (string replace -r '^.*apps\.' '' "$pos")
            set -a extra_tags $app_tag
        end
    end
    set -l all_tags $_flag_t $extra_tags

    just -q mxc::_export $dest

    # Dispatch to specific adapter for single-app tag if configured
    if test (count $all_tags) -eq 1
        set -l app $all_tags[1]
        set -l adp (env APP="$app" yq -o=json '.apps[strenv(APP)].adapter' "$dest/vars.yml" | jq -r 'if type == "array" then .[0] else . end')
        # Previous lookup re-evaluated CUE after vars.yml had been exported:
        # set -l adp (env -C $dest cue export -e "adapters.catalog.apps.\"$app\".adapter" --out json 2>/dev/null | yq '. | if type == "array" then .[0] else . end' 2>/dev/null)
        switch "$adp"
            case kustomize
                just -q mxc::build-kustomize $app $dest
                exit 0
            case helm
                just -q mxc::build-helm $app $dest
                exit 0
        end
    end

    set -l pass_args
    for t in $all_tags
        set -a pass_args "-t" $t
    end
    for e in $_flag_exclude_tag
        set -a pass_args "--exclude-tag" $e
    end
    just -q mxc::build-kluctl $dest $pass_args
# ============================================================================
# STAGE 3: DIFF (PREVIEW CHANGES)
# ============================================================================

# Diff manifests using Kluctl engine (encapsulates Kluctl-specific flag filtering)
# Usage: just mxc::diff-kluctl [dest] [-t <tag>] [--dry-run] [-d/--dest <cluster>]
[group('kluctl')]
[no-cd]
diff-kluctl dest=TARGET *args="":
    #!/usr/bin/env fish
    mkdir -p {{ BUILD_DIR }}
    # Cluster selection: positional dest (back-compat), else the -d/--dest flag.
    set -l raw_args "{{ dest }}" (string split -n ' ' -- "{{ args }}")
    argparse --ignore-unknown 't/include-tag=+' 'exclude-tag=+' 'd/dest=' 'y/yes' 'dry-run' -- $raw_args; or exit 1
    set -l DEST "{{ TARGET }}"
    set -l extra_args $argv
    if set -q _flag_d
        set DEST $_flag_d
        # Drop a leftover positional dest when the flag was also given.
        if test (count $extra_args) -ge 1; and not string match -q -- "-*" "$extra_args[1]"
            set extra_args $extra_args[2..-1]
        end
    else if test (count $extra_args) -ge 1
        set DEST $extra_args[1]
        set extra_args $extra_args[2..-1]
    end
    set -l kluctl_args
    for t in $_flag_t
        set -a kluctl_args "--include-tag" $t
    end
    for e in $_flag_exclude_tag
        set -a kluctl_args "--exclude-tag" $e
    end
    for extra in $extra_args
        if not test "$extra" = "--prune" -o "$extra" = "--force-apply"
            set -a kluctl_args $extra
        end
    end
    set -l command_args kluctl diff -t $DEST --ignore-kluctl-metadata --replace-on-error --render-output-dir {{ BUILD_DIR }} $kluctl_args
    if set -q DEBUG; and test "$DEBUG" = "1"
        echo "▶ Running: "(string join ' ' -- (string escape -- $command_args))
    end
    command $command_args

# Diff manifests using Kustomize adapter
[group('mxc-adapters')]
[no-cd]
@diff-kustomize app dest=TARGET: (build-kustomize app dest)
    kubectl diff -k {{ BUILD_DIR }}/kustomize/{{ app }}

# Diff values using Helm adapter
[group('mxc-adapters')]
[no-cd]
@diff-helm app dest=TARGET: (build-helm app dest)
    helm diff upgrade $(yq '.helmChart | [(.releaseName // "'{{ app }}'"), (.repo + ("/" + .chartName // "")), "--version", .chartVersion, "--namespace", (.namespace // "default")] | join(" ")' {{ BUILD_DIR }}/helm/{{ app }}/app.yaml) $([ -s {{ BUILD_DIR }}/helm/{{ app }}/values.yaml ] && echo "-f {{ BUILD_DIR }}/helm/{{ app }}/values.yaml")

# High-level diff dispatcher
[group('kluctl')]
[no-cd]
diff *args="":
    #!/usr/bin/env fish
    set -l raw_args (string split -n ' ' -- "{{ args }}")
    set -l dest "{{ TARGET }}"
    set -l extra_tags
    argparse --ignore-unknown 't/include-tag=+' 'exclude-tag=+' 'd/dest=' 'y/yes' 'dry-run' 'i/interactive' -- $raw_args 2>/dev/null
    if set -q _flag_d
        set dest $_flag_d
    end
    for pos in $argv
        if test -d "$pos" -o -d "{{ GIT_ROOT }}/$pos"
            set dest $pos
        else if not string match -q -- "-*" "$pos"
            # Extract app name if passed as cluster.apps.name or apps.name or name
            set -l app_tag (string replace -r '^.*apps\.' '' "$pos")
            set -a extra_tags $app_tag
        end
    end
    set -l all_tags $_flag_t $extra_tags

    just -q mxc::_ensure-vars $dest

    # Dispatch single-app operations to the selected adapter.
    if test (count $all_tags) -eq 1
        set -l app $all_tags[1]
        set -l adp (env APP="$app" yq -o=json '.apps[strenv(APP)].adapter' "$dest/vars.yml" | jq -r 'if type == "array" then .[0] else . end')
        # Previous lookup re-evaluated CUE on every diff:
        # set -l adp (env -C $dest cue export -e "adapters.catalog.apps.\"$app\".adapter" --out json 2>/dev/null | yq '. | if type == "array" then .[0] else . end' 2>/dev/null)
        switch "$adp"
            case kustomize
                just -q mxc::diff-kustomize $app $dest
                exit 0
            case helm
                just -q mxc::diff-helm $app $dest
                exit 0
        end
    end

    set -l pass_args
    for t in $all_tags
        set -a pass_args "-t" $t
    end
    for e in $_flag_exclude_tag
        set -a pass_args "--exclude-tag" $e
    end
    if set -q _flag_dry_run
        set -a pass_args "--dry-run"
    end
    just -q mxc::diff-kluctl $dest $pass_args

# ============================================================================
# STAGE 4: RUN (ENVIRONMENT EXECUTION)
# ============================================================================

# Run manifests using Kluctl engine
# Usage: just mxc::run-kluctl [dest] [-t <tag>] [--dry-run] [--yes] [-d/--dest <cluster>]
[group('kluctl')]
[no-cd]
run-kluctl dest=TARGET *args="":
    #!/usr/bin/env fish
    mkdir -p {{ BUILD_DIR }}
    # Cluster selection: positional dest (back-compat), else the -d/--dest flag.
    set -l raw_args "{{ dest }}" (string split -n ' ' -- "{{ args }}")
    argparse --ignore-unknown 't/include-tag=+' 'exclude-tag=+' 'd/dest=' 'y/yes' 'dry-run' -- $raw_args; or exit 1
    set -l DEST "{{ TARGET }}"
    set -l extra_args $argv
    if set -q _flag_d
        set DEST $_flag_d
        # Drop a leftover positional dest when the flag was also given.
        if test (count $extra_args) -ge 1; and not string match -q -- "-*" "$extra_args[1]"
            set extra_args $extra_args[2..-1]
        end
    else if test (count $extra_args) -ge 1
        set DEST $extra_args[1]
        set extra_args $extra_args[2..-1]
    end
    set -l kluctl_args
    for t in $_flag_t
        set -a kluctl_args "--include-tag" $t
    end
    for e in $_flag_exclude_tag
        set -a kluctl_args "--exclude-tag" $e
    end
    if set -q _flag_y
        set -a kluctl_args "--yes"
    end
    if set -q _flag_dry_run
        set -a kluctl_args "--dry-run"
    end
    for extra in $extra_args
        set -a kluctl_args $extra
    end
    # No -t: a cluster model has exactly one target (.mxc/kluctl/.kluctl.yml), and
    # kluctl selects it on its own. Passing a name only created a second way to be
    # wrong (model path vs target name).
    #
    # PRE-FLIGHT: kluctl renders a helmChart (git-sourced included) into
    # helm-rendered.yaml and ABORTS mid-render when the kustomization does not
    # list it. That payload shape is produced by the EXPORT, and an export run
    # with a stale vendored adapter (cue.mod/pkg is untracked) silently drops the
    # entry — leaving a committed-looking tree that cannot deploy. Fail here with
    # the fix, instead of inside kluctl's render phase.
    set -l vars_file "$DEST/.mxc/kluctl/vars.yml"
    if test -f "$vars_file"
        set -l bad
        for app in (yq -r '.apps | to_entries[] | select(.value.helmChart != null and .value.helmChart != {}) | .key' "$vars_file")
            set -l res (yq -r --arg a "$app" '(.apps[$a].kustomize.resources // []) | join(",")' "$vars_file")
            if not string match -q -- '*helm-rendered.yaml*' "$res"
                set -a bad $app
            end
        end
        if test (count $bad) -gt 0
            echo "✗ kluctl payload is STALE for: $bad" >&2
            echo "  The kustomization of a charted app does not list helm-rendered.yaml," >&2
            echo "  which means it was exported by an outdated adapter. Fix:" >&2
            echo "    just mxc::vendir-sync -d $DEST && just mxc::export --adapters kluctl -d $DEST" >&2
            exit 1
        end
    end
    set -l command_args kluctl deploy --replace-on-error --render-output-dir {{ BUILD_DIR }} $kluctl_args
    if set -q DEBUG; and test "$DEBUG" = "1"
        echo "▶ Running: "(string join ' ' -- (string escape -- $command_args))
    end
    command $command_args

# Run manifests using Kustomize adapter
[group('mxc-adapters')]
[no-cd]
@run-kustomize app dest=TARGET: (build-kustomize app dest)
    #!/usr/bin/env fish
    set -l command_args kubectl apply -k "{{ BUILD_DIR }}/kustomize/{{ app }}"
    if set -q DEBUG; and test "$DEBUG" = "1"
        echo "▶ Running: "(string join ' ' -- (string escape -- $command_args))
    end
    command $command_args

# Run values using Helm adapter
[group('mxc-adapters')]
[no-cd]
@run-helm app dest=TARGET: (build-helm app dest)
    helm upgrade --install $(yq '.helmChart | [(.releaseName // "'{{ app }}'"), (.repo + ("/" + .chartName // "")), "--version", .chartVersion, "--namespace", (.namespace // "default"), "--create-namespace"] | join(" ")' {{ BUILD_DIR }}/helm/{{ app }}/app.yaml) $([ -s {{ BUILD_DIR }}/helm/{{ app }}/values.yaml ] && echo "-f {{ BUILD_DIR }}/helm/{{ app }}/values.yaml")

# Adapter alias for backwards compatibility
# Usage: just mxc::deploy-kluctl [dest] [-t <tag>] [-d/--dest <cluster>]
[group('kluctl')]
[no-cd]
@deploy-kluctl dest=TARGET *args="":
    just -q mxc::run-kluctl {{ dest }} {{ args }}

# High-level run dispatcher
[group('kluctl')]
[no-cd]
_run-dispatch refresh="true" *args="":
    #!/usr/bin/env fish
    set -l raw_args (string split -n ' ' -- "{{ args }}")
    set -l dest "{{ TARGET }}"
    set -l extra_tags
    argparse --ignore-unknown 't/include-tag=+' 'exclude-tag=+' 'd/dest=' 'y/yes' 'dry-run' 'i/interactive' -- $raw_args 2>/dev/null
    if set -q _flag_d
        set dest $_flag_d
    end
    for pos in $argv
        if test -d "$pos" -o -d "{{ GIT_ROOT }}/$pos"
            set dest $pos
        else if not string match -q -- "-*" "$pos"
            # Extract app name if passed as cluster.apps.name or apps.name or name
            set -l app_tag (string replace -r '^.*apps\.' '' "$pos")
            set -a extra_tags $app_tag
        end
    end
    set -l all_tags $_flag_t $extra_tags

    if test "{{ refresh }}" = "true"
        just -q mxc::_export $dest
    else
        just -q mxc::_ensure-vars $dest
    end

    # Dispatch single-app operations to the selected adapter.
    if test (count $all_tags) -eq 1
        set -l app $all_tags[1]
        set -l adp (env APP="$app" yq -o=json '.apps[strenv(APP)].adapter' "$dest/vars.yml" | jq -r 'if type == "array" then .[0] else . end')
        # Previous lookup re-evaluated CUE on every apply:
        # set -l adp (env -C $dest cue export -e "adapters.catalog.apps.\"$app\".adapter" --out json 2>/dev/null | yq '. | if type == "array" then .[0] else . end' 2>/dev/null)
        switch "$adp"
            case kustomize
                just -q mxc::run-kustomize $app $dest
                exit 0
            case helm
                just -q mxc::run-helm $app $dest
                exit 0
        end
    end

    set -l pass_args
    for t in $all_tags
        set -a pass_args "-t" $t
    end
    for e in $_flag_exclude_tag
        set -a pass_args "--exclude-tag" $e
    end
    if set -q _flag_y
        set -a pass_args "--yes"
    end
    if set -q _flag_dry_run
        set -a pass_args "--dry-run"
    end
    just -q mxc::run-kluctl $dest $pass_args

# Run manifests and refresh vars.yml first.
[group('kluctl')]
[no-cd]
run *args="":
    just -q mxc::_run-dispatch "true" {{ args }}

# High-level aliases for run
[group('kluctl')]
[no-cd]
@deploy *args="":
    just -q mxc::run {{ args }}

[group('kluctl')]
[no-cd]
@apply *args="":
    just -q mxc::_run-dispatch "false" {{ args }}
# Export adapter-oriented outputs once the corresponding CUE projections exist.
# Usage: just mxc::export-argocd [dest] [expr] [-d/--dest <cluster>]
[group('mxc')]
export-argocd dest=TARGET expr="adapters.argocd.output" *args="":
    #!/usr/bin/env fish
    # Cluster selection: positional dest (back-compat), else the -d/--dest flag.
    set -l raw "{{ dest }}" "{{ expr }}" (string split -n ' ' -- "{{ args }}")
    argparse --ignore-unknown 'd/dest=' -- $raw; or exit 1
    # Positional tokens only: a flag value that just bound to dest/expr is not positional.
    set -l pos
    for p in $argv
        if not string match -q -- "-*" "$p"
            set -a pos "$p"
        end
    end
    set -l DEST "{{ TARGET }}"
    set -l EXPR "adapters.argocd.output"
    if set -q _flag_d
        set DEST $_flag_d
    else if test (count $pos) -ge 1
        set DEST $pos[1]
    end
    if test (count $pos) -ge 2
        set EXPR $pos[2]
    end
    just -q mxc::_render --dest "$DEST" --plane argocd --expr "$EXPR"
