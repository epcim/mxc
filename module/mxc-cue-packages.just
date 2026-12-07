# CUE module package lifecycle, mounted by mxc.just as the nested
# mxc::packages:: module. Scope: get/tidy (sync), update+vendor (update),
# orphan prune, OCI packaging and publish, GHCR auth. The dispatch keeps the
# two current artifacts (mxc, mxc-library); generalizing the recipes to
# arbitrary module paths is a recorded follow-up. Call the recipes directly:
#   just mxc::packages::<recipe>

set quiet := true
# Pass recipe arguments to shebang scripts as real positional arguments.
set positional-arguments := true

# MXC_DIR is the base directory of this MXC setup (where this file lives).
MXC_DIR := source_dir()
# GIT_ROOT is the real git repository root: env override, else the parent of
# the mxc checkout (module/ is one level below the checkout root).
GIT_ROOT := env_var_or_default("GIT_ROOT", MXC_DIR / "../..")
TARGET := env('MXC_TARGET', '')
GHCR_USER := env('GHCR_USER', '')
[private]
_module_dir := if path_exists(source_dir() + "/module/cue.mod") == "true" { source_dir() + "/module" } else if path_exists(source_dir() + "/schema") == "true" { source_dir() } else { MXC_DIR + "/module" }
# The registry config lives at the repository level (mxc/cue.mod), one level
# above the module root; MXC_DIR here is module/.
[private]
_registry_config := "file:" + MXC_DIR + "/../cue.mod/registry.cue"

# Sync or fetch native CUE module dependencies (from OCI registries or local context)
# Usage:
#   just mxc::packages::sync                   # cue mod tidy in the target dir
#   just mxc::packages::sync <module>          # cue mod get <module>
#   Target dir: -d/--dest <cluster> > MXC_TARGET env > cwd.
[group('packages')]
[no-cd]
sync *args="":
    #!/usr/bin/env fish
    argparse --ignore-unknown 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l DEST "{{ TARGET }}"
    if set -q _flag_d
        set DEST $_flag_d
    end
    test -n "$DEST"; and cd "{{ GIT_ROOT }}/$DEST"
    set -l MOD ""
    if test (count $argv) -ge 1
        set MOD $argv[1]
    end
    if test -n "$MOD"
        echo "▶ Getting native CUE module $MOD"
        cue mod get $MOD
        echo "✓ Module $MOD added/updated."
    else
        echo "▶ Tidying and fetching native CUE module dependencies"
        cue mod tidy
        echo "✓ Native CUE modules synced."
    end

# Update and vendor CUE module dependencies from OCI registry into cue.mod/pkg/
# Usage: just mxc::packages::update [module] [version]
#   Runs in the current directory (a module root with cue.mod/pkg).
[group('packages')]
update module="" version="latest":
    #!/usr/bin/env bash
    set -euo pipefail

    TARGET_MODULE="{{ module }}"
    TARGET_VERSION="{{ version }}"
    PKGS=()

    if [ -n "$TARGET_MODULE" ]; then
        PKGS=("$TARGET_MODULE")
    elif [ -d "cue.mod/pkg" ]; then
        while IFS= read -r pkg_dir; do
            rel="${pkg_dir#cue.mod/pkg/}"
            if [[ "$rel" == github.com/*/* ]] || [[ "$rel" == gitlab.com/*/* ]] || [[ "$rel" == cue.dev/*/* ]]; then
                PKGS+=("$rel")
            fi
        done < <(find cue.mod/pkg -mindepth 3 -maxdepth 3 -type d 2>/dev/null)
    fi

    if [ ${#PKGS[@]} -eq 0 ]; then
        echo "No external packages detected in cue.mod/pkg/."
        exit 0
    fi

    for pkg in "${PKGS[@]}"; do
        echo "▶ Updating $pkg@$TARGET_VERSION..."
        cue mod get "$pkg@$TARGET_VERSION"

        pkg_name=$(basename "$pkg")
        CACHE_DIR=""
        for base in ~/Library/Caches/cue ~/.cache/cue; do
            if [ -d "$base" ]; then
                found=$(find "$base" -type d -name "${pkg_name}@*" 2>/dev/null | grep -E "/extract/${pkg}@[^/]+$" | LC_ALL=C sort -V | tail -n 1 || true)
                if [ -n "$found" ]; then
                    CACHE_DIR="$found"
                    break
                fi
            fi
        done

        if [ -n "$CACHE_DIR" ] && [ -d "$CACHE_DIR" ]; then
            echo "▶ Syncing from $CACHE_DIR to cue.mod/pkg/$pkg..."
            mkdir -p "cue.mod/pkg/$pkg"
            rsync -a --delete "$CACHE_DIR/" "cue.mod/pkg/$pkg/"
            cue mod edit --drop-require "${pkg}@v0" 2>/dev/null || true
            echo "✓ Successfully updated and vendored $pkg ($(basename "$CACHE_DIR"))"
        else
            echo "✓ Successfully updated $pkg"
        fi
    done

# Prune orphaned vendored CUE trees under cue.mod/pkg/
#
# A cluster's cue.mod/pkg/ is untracked (.gitignore: **/cue.mod/pkg/*), so
# vendir can add trees but never removes ones it stops managing. Stale copies
# (an old `mxc@v0`, a retired `mxc-library@v0`, a stray example module) stay on
# disk forever. They are never imported, so they cost no evaluation time, but
# they are a trust hazard: a future import silently resolves to the frozen
# copy. This recipe finds and, with --apply, removes them.
#
# Managed paths are read from each cluster's vendir.yml. Anything under
# cue.mod/pkg/ that is not managed (and is not a parent directory of a managed
# path) is an orphan candidate. A managed path is NEVER deleted.
#
# Safety: dry-run by default; refuses to run while a zz_*.cue render overlay
# exists; only deletes directories inside cue.mod/pkg/.
#
# Usage:
#   just mxc::packages::prune                      # dry-run, all clusters
#   just mxc::packages::prune -d mxc-clusters/cluster-home
#   just mxc::packages::prune --apply              # delete the orphans
[group('packages')]
[no-cd]
prune *args="":
    #!/usr/bin/env fish
    argparse --ignore-unknown 'a/apply' 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or return 1
    set -l APPLY 0
    if set -q _flag_apply
        set APPLY 1
    end

    # Cluster selection: -d/--dest, else MXC_TARGET, else every mxc-clusters/*.
    set -l CLUSTERS
    if set -q _flag_d
        set -a CLUSTERS $_flag_d
    else if set -q MXC_TARGET; and test -n "$MXC_TARGET"
        set -a CLUSTERS "$MXC_TARGET"
    else
        for d in (find "{{ GIT_ROOT }}/mxc-clusters" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)
            set -a CLUSTERS $d
        end
    end
    if test (count $CLUSTERS) -eq 0
        echo "✗ No cluster directories found." >&2
        return 1
    end

    if test $APPLY -eq 1
        echo "▶ Pruning orphaned CUE packages (apply)"
    else
        echo "▶ Pruning orphaned CUE packages (dry-run; pass --apply to delete)"
    end

    set -l removed 0
    set -l orphan_total 0

    for cluster in $CLUSTERS
        # Accept absolute or repo-relative cluster paths.
        set -l CLUSTER ""
        if test -d "$cluster"
            set CLUSTER $cluster
        else if test -d "{{ GIT_ROOT }}/$cluster"
            set CLUSTER "{{ GIT_ROOT }}/$cluster"
        end
        if test -z "$CLUSTER"
            echo "  ⚠ skip: not a directory: $cluster" >&2
            continue
        end

        set -l PKGROOT "$CLUSTER/cue.mod/pkg"
        if not test -d "$PKGROOT"
            continue
        end

        echo "▸ $CLUSTER"
        echo "  pkg: $PKGROOT"

        # Refuse to prune while a render overlay is live in this cluster.
        set -l overlays (find "$CLUSTER" -maxdepth 1 -type f -name 'zz_*.cue' 2>/dev/null)
        if test (count $overlays) -gt 0
            echo "  ⚠ skip: a render overlay is present (is a render running?):" >&2
            for o in $overlays
                echo "      $o" >&2
            end
            continue
        end

        # Managed paths from vendir.yml (uncommented `path:` entries only).
        set -l VENDIR "$CLUSTER/vendir.yml"
        if not test -f "$VENDIR"
            echo "  ⚠ skip: no vendir.yml, cannot tell managed paths" >&2
            continue
        end
        # Only top-level package roots are managed paths. Nested `contents:`
        # entries (for example `.` or `../../mxc/module`) are not package roots.
        set -l managed (string replace -rf '^\s*-?\s*path:\s*(\S+)\s*$' '$1' (grep -E '^[[:space:]]*-?[[:space:]]*path:[[:space:]]*cue\.mod/pkg/' "$VENDIR" | grep -v '^[[:space:]]*#'))
        # A path that appears only in a COMMENTED-OUT block is retired by
        # policy: vendir no longer syncs it, but the tree is kept on disk on
        # purpose. Report it, never delete it.
        set -l retired (string replace -rf '^\s*#\s*-?\s*path:\s*(cue\.mod/pkg/\S+)\s*$' '$1' (grep -E '^[[:space:]]*#[[:space:]]*-?[[:space:]]*path:[[:space:]]*cue\.mod/pkg/' "$VENDIR"))
        echo "  managed:" (string join ', ' $managed)
        if test (count $retired) -gt 0
            echo "  retired (kept):" (string join ', ' $retired)
        end

        # Candidates: module roots under cue.mod/pkg
        #   depth 3 = <host>/<org>/<name>  (github.com/epcim/mxc)
        #   depth 1 = <host>               (mxc.dev, only when not a parent)
        set -l candidates
        for c in (find "$PKGROOT" -mindepth 3 -maxdepth 3 -type d 2>/dev/null)
            set -a candidates $c
        end
        for c in (find "$PKGROOT" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)
            # Keep a host directory when it is a parent of a managed path.
            set -l is_parent 0
            for m in $managed
                if string match -q -- "$c/*" "{{ GIT_ROOT }}/$CLUSTER/$m" ; or string match -q -- "$c/*" "$CLUSTER/$m"
                    set is_parent 1
                end
            end
            if test $is_parent -eq 0
                set -a candidates $c
            end
        end

        set -l orphans
        for c in $candidates
            # Relative form for comparison with vendir paths.
            set -l rel (string replace "$CLUSTER/" '' "$c")
            set -l keep 0
            for m in $managed
                if test "$rel" = "$m"
                    set keep 1
                end
            end
            if test $keep -eq 0
                set -a orphans $c
            end
        end

        if test (count $orphans) -eq 0
            echo "  ✓ no orphans"
            continue
        end

        for o in $orphans
            set -l rel (string replace "$CLUSTER/" '' "$o")
            set -l n (count (find "$o" -type f 2>/dev/null))
            set -l is_retired 0
            for r in $retired
                if test "$rel" = "$r"
                    set is_retired 1
                end
            end
            if test $is_retired -eq 1
                echo "  ○ retired, kept: $rel ($n files)"
                continue
            end
            echo "  ✗ orphan: $rel ($n files)"
            set orphan_total (math $orphan_total + 1)
            if test $APPLY -eq 1
                # Guard: only ever delete inside cue.mod/pkg.
                if not string match -q -- "$PKGROOT/*" "$o"
                    echo "    ⚠ refused: outside $PKGROOT" >&2
                    continue
                end
                rm -rf "$o"
                set removed (math $removed + 1)
                echo "    deleted"
            end
        end
    end

    echo
    if test $APPLY -eq 1
        echo "✓ Removed $removed of $orphan_total orphan(s)."
        echo "  Next: run 'vendir sync' in each changed cluster to confirm it still resolves."
    else
        echo "ℹ $orphan_total orphan(s) found. Re-run with --apply to delete."
    end

    # Lock/config drift is reported, never rewritten silently.
    for cluster in $CLUSTERS
        set -l LOCK "$cluster/vendir.lock.yml"
        set -l VENDIR "$cluster/vendir.yml"
        if test -f "$LOCK"; and test -f "$VENDIR"
            for lp in (string replace -rf '^\s*-?\s*path:\s*(\S+)\s*$' '$1' (grep -E '^[[:space:]]*-?[[:space:]]*path:[[:space:]]*\S' "$LOCK"))
                if not grep -qs -F -- "path: $lp" "$VENDIR"
                    echo "  ⚠ lock drift: $LOCK lists '$lp' but vendir.yml does not; regenerate the lock."
                end
            end
        end
    end

# GHCR credential helpers for the OCI publish path
[group('mxc-oci')]
ghcr-status:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "GHCR_USER={{ GHCR_USER }}"
    if [[ -n "${GHCR_PAT:-}" ]]; then
        echo "GHCR_PAT=set"
    else
        echo "GHCR_PAT=unset"
    fi

[group('mxc-oci')]
ghcr-login:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ -z "${GHCR_USER:-{{ GHCR_USER }}}" ]]; then
        echo "GHCR_USER is required; set GHCR_USER environment variable" >&2
        exit 1
    fi
    if [[ -z "${GHCR_PAT:-}" ]]; then
        echo "GHCR_PAT is required; refusing GHCR login" >&2
        exit 1
    fi
    user="${GHCR_USER:-{{ GHCR_USER }}}"
    printf '%s' "$GHCR_PAT" | docker login ghcr.io -u "$user" --password-stdin

# Package a CUE module artifact as a dry-run publish (validates the module)
# Usage: just mxc::packages::package [artifact] [version] [args...]
#   Artifact dispatch: mxc|core, mxc-library|library.
[group('packages')]
package artifact="mxc" version="" *args="":
    just mxc::packages::_package {{ artifact }} {{ version }} {{ args }}

# Publish a CUE module artifact to the OCI registry
# Usage: just mxc::packages::publish [artifact] [version] [args...]
#   Artifact dispatch: mxc|core, mxc-library|library. Logs into GHCR first.
[group('packages')]
publish artifact="mxc" version="" *args="": ghcr-login
    just mxc::packages::_publish {{ artifact }} {{ version }} {{ args }}

[no-cd]
_package artifact version *args="":
    #!/usr/bin/env bash
    set -euo pipefail
    export CUE_REGISTRY='{{ _registry_config }}'
    case "{{ artifact }}" in \
      mxc|core) \
        cd "{{ _module_dir }}" && cue mod tidy --check && cue vet ./schema/... && cue vet ./adapters/... && just mxc::test::alpha && cue mod publish "{{ version }}" --dry-run --json {{ args }} ;; \
      mxc-library|library) \
        cd "${MXC_LIBRARY_DIR:-{{ GIT_ROOT }}/mxc-library/module}" && cue mod tidy --check && cue vet ./... && cue mod publish "{{ version }}" --dry-run --json {{ args }} ;; \
      *) \
        echo "Unknown artifact: {{ artifact }}" >&2; exit 1 ;; \
    esac

[no-cd]
_publish artifact version *args="":
    #!/usr/bin/env bash
    set -euo pipefail
    export CUE_REGISTRY='{{ _registry_config }}'
    case "{{ artifact }}" in \
      mxc|core) \
        cd "{{ _module_dir }}" && cue mod tidy --check && cue vet ./schema/... && cue vet ./adapters/... && just mxc::test::alpha && cue mod publish "{{ version }}" {{ args }} ;; \
      mxc-library|library) \
        cd "${MXC_LIBRARY_DIR:-{{ GIT_ROOT }}/mxc-library/module}" && cue mod tidy --check && cue vet ./... && cue mod publish "{{ version }}" {{ args }} ;; \
      *) \
        echo "Unknown artifact: {{ artifact }}" >&2; exit 1 ;; \
    esac
