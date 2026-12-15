# MXC model test gates, mounted by mxc.just as the nested mxc::test:: module.
# Scope: validation of the MXC MODEL (topology, app contracts, defaults fold,
# package layout) even though the gates are CUE-implemented. Generic CUE
# tooling lives in mxc-cue.just. Call the recipes directly:
#   just mxc::test::<gate>          # one gate
#   just mxc::test::all             # the full suite (CI entry)

set quiet := true
# Pass recipe arguments to shebang scripts as real positional arguments.
set positional-arguments := true

# MXC_DIR is the base directory of this MXC setup (where this file lives).
MXC_DIR := source_dir()
# GIT_ROOT is the real git repository root: env override, else the parent of
# the mxc checkout (module/ is one level below the checkout root).
GIT_ROOT := env_var_or_default("GIT_ROOT", MXC_DIR / "../..")
TARGET := env('MXC_TARGET', '')
[private]
_module_dir := if path_exists(source_dir() + "/module/cue.mod") == "true" { source_dir() + "/module" } else if path_exists(source_dir() + "/schema") == "true" { source_dir() } else { MXC_DIR + "/module" }

# Demo modules carry an untracked cue.mod/pkg copy (gitignored), so a fresh
# clone or `git clean -xdf` has none and the gate dies with
# "cannot find module providing package github.com/epcim/mxc/adapters/...".
# vendir.yml sources the local module/, so recreating it needs no network.
# Every gate that compiles a demo calls this first; mxc/test/ needs no guard,
# its cue.mod/pkg/github.com/epcim/mxc is a tracked symlink to module/.
[private]
[no-cd]
_ensure-vendor dir:
    #!/usr/bin/env bash
    set -euo pipefail
    d="{{ dir }}"
    # Relative arguments are GIT_ROOT-relative (as the gates pass them); the
    # recipe's own cwd is the module dir, so never resolve against it.
    case "$d" in /*) ;; *) d="{{ GIT_ROOT }}/$d" ;; esac
    test -d "$d/cue.mod/pkg/github.com/epcim/mxc" && exit 0
    # vendir.yml sources the local module/, so this needs no network. A demo
    # without one cannot be repaired silently; say so instead of guessing.
    test -f "$d/vendir.yml" || { echo "✗ no vendir.yml in $d, cannot vendor its copy" >&2; exit 1; }
    (cd "$d" && vendir sync >/dev/null)

# Run the core schema and bind fixture validations (CI checks)
[group('test')]
[no-cd]
topology:
    #!/usr/bin/env bash
    set -euo pipefail
    (cd {{ _module_dir }} && cue vet ./schema/...)
    # File arguments, not ./...: package mode resolves cue.dev registry
    # dependencies through the network, which breaks offline sandboxes and CI
    # without registry egress. File mode resolves the same imports from the
    # local module cache, so the gate stays green offline.
    (cd {{ _module_dir }}/../test && cue vet ./*.cue)
    (cd {{ _module_dir }}/../test && cue export ./topology.cue -e topologyFixture --out json) | jq -e '.location.cloud.location["aws-us-east-2"].cluster.gc01.clusterName == "gc01" and .location.cloud.location["aws-us-east-2"].cluster.gc01.apps.data["kafka-01"].appName == "kafka" and .location.edge.location["site-prague"].cluster.edge01.apps.iot.esphome.appName == "esphome"' >/dev/null
    (cd {{ _module_dir }}/../test && cue export ./topology.cue -e adapterIdentityFixture --out json) | jq -e '.simple.output.appName == "kafka" and .customized.appInstance == "kafka-shard-0"' >/dev/null
    (cd {{ _module_dir }}/../test && cue export ./bind.cue -e bindFlux.adapters.flux.output.apps --out json) | jq -e 'keys == ["podinfo/podinfo"]' >/dev/null
    (cd {{ _module_dir }}/../test && cue export ./bind.cue -e bindFluxFiltered.adapters.flux.output.apps --out json) | jq -e 'keys == ["podinfo/podinfo"]' >/dev/null
    # The catalog is keyed by the model identity `<category>/<appKey>`, not by
    # appName: appName is not unique across categories (sys/traefik and
    # zone-service/traefik both say "traefik").
    (cd {{ _module_dir }}/../test && cue export ./bind.cue -e bindCatalog.adapters.catalog.apps --out json) | jq -e 'keys == ["demo/podinfo"]' >/dev/null

# Address and plane-resolution gate. The selector index is the one structure
# every command depends on, and it broke twice (a guarded namespace expression,
# a rendered FLUX column). Assert its shape instead of trusting it.
#
#   - every app instance resolves to exactly one namespace, category and key
#   - flux/kluctl are booleans, never absent
#   - `mxc::apps` exits 0 and prints aligned rows with a yes/no/- verdict
#   - a bare instance key that names two instances is refused as ambiguous
[group('test')]
index:
    #!/usr/bin/env bash
    set -euo pipefail
    demo=mxc/demo/cluster-pkgflat
    cd {{ GIT_ROOT }}
    just -q mxc::test::_ensure-vendor "$demo"

    out=$(just -q mxc::apps -d "$demo")
    header=$(head -1 <<<"$out")
    [[ "$header" == *CATEGORY/APPKEY* ]] || { echo "missing header: $header" >&2; exit 1; }
    rows=$(tail -n +2 <<<"$out" | grep -c . || true)
    [[ "$rows" -ge 1 ]] || { echo "no app rows for $demo" >&2; exit 1; }
    # Four columns per row, and the verdict column is one of yes/no/-
    tail -n +2 <<<"$out" | awk 'NF < 4 {exit 1} $NF !~ /^(yes|no|-)$/ {exit 1}'

    # The model identity is <category>/<appKey>; the namespace is where the
    # payload lands, so it must be concrete too. This assertion is deliberately
    # self-contained (its own expression, not the recipe's variable): a test
    # that reuses the implementation cannot catch a broken implementation.
    env -C "$demo" cue export --out json -e '[
        for catKey, catApps in cluster.apps
        for _appKey, a in catApps {
            category: catKey
            appKey: _appKey
            appName: (a & {appName: string}).appName
            namespace: (a & {kustomize: {namespace: string}}).kustomize.namespace
        }]' |
        jq -e 'length > 0 and all(.[]; (.namespace | length) > 0 and (.category | length) > 0 and (.appKey | length) > 0 and (.appName | length) > 0)' >/dev/null

# Validate the AD-031 R2 defaults fold on the dedicated example
[group('test')]
[no-cd]
defaults-fold:
    #!/usr/bin/env bash
    set -euo pipefail
    d="{{ _module_dir }}/../demo/defaults-fold"
    just -q mxc::test::_ensure-vendor "$d"
    cd "$d"
    cue vet -c=false ./...
    # Root fills the keys the site and the cluster do not declare; site and
    # cluster win over the root per key.
    cue export . -e adapters.flux.defaults --out json | jq -e '.env.TZ == "UTC" and .env.GLOBAL_TIER == "site" and .env.CLUSTER_SEAT == "prague" and .k8s.storage.defaultClass == "longhorn" and .k8s.storage.classes.fast == "local-path" and .k8s.storage.classes.backup == "s3" and .k8s.distribution == "k8s"' >/dev/null
    # Both apps export; one takes the folded defaults, one extends them.
    # One engine block decides the plane (AD-041), so only a declared flux app
    # is in the Flux export; the key is <namespace>/<appName>.
    cue export . -e 'adapters.flux.output.apps' --out json | jq -e '.["demo/plain"] != null and .["demo/extended"] != null' >/dev/null
    # The app take-and-extend contract: override, delete, append, nested map.
    cd {{ _module_dir }}/../test
    cue export ./defaults_merge.cue -e 'foldResolved' --out json | jq -e '.env.TIER == "lab" and .env.ZONE == "prague" and .env.TZ == "UTC" and .k8s.storage.defaultClass == "longhorn" and .k8s.storage.classes.fast == "local-path" and .extra.one == "value"' >/dev/null
    # The bind site folds the ancestor chain into the cluster it projects.
    cue export ./bind.cue -e 'bindInherited.adapters.flux.defaults' --out json | jq -e '.env.CLUSTER_VAR == "cluster" and .env.ROOT_VAR == "root" and .k8s.storage.defaultClass == "cluster-class" and .k8s.storage.classes.fast == "root-fast"' >/dev/null
    cue export ./defaults_merge.cue -e 'takeResolved' --out json | jq -e '.env.TIER == "prod" and .env.ZONE == "prague" and (.k8s | has("distribution") | not) and .k8s.storage.classes.slow == "nvme" and .k8s.storage.classes.fast == "local-path" and .k8s.ingress.annotations.a == "node" and .k8s.ingress.annotations.b == "app" and (.k8s.runtime.tolerations | length) == 2' >/dev/null
    echo "✓ Defaults fold example validated."

# Validate the cluster-local chart boilerplate demo
[group('test')]
[no-cd]
chart-boilerplate:
    #!/usr/bin/env bash
    set -euo pipefail
    d="{{ _module_dir }}/../demo/chart-boilerplate"
    just -q mxc::test::_ensure-vendor "$d"
    cd "$d"
    # The gate is cue vet. check.cue binds every expected value to the value the
    # Flux adapter rendered, so this also proves the boilerplate reaches the
    # HelmRelease and that the app override wins.
    cue vet -c=false ./...
    echo "✓ Chart boilerplate demo validated."

# Validate the AD-028 Stage C full-parameter projection
[group('test')]
[no-cd]
app-contract:
    #!/usr/bin/env bash
    set -euo pipefail
    cd {{ _module_dir }}/../test
    cue vet -c=false ./contract.cue
    # One dataset per app carries every domain: universal keys, container keys,
    # the resolved chart coordinates, and the engine blocks. Keyed by the model
    # identity `<category>/<appKey>`, like the Flux plane.
    cue export ./contract.cue -e contractCatalog.adapters.catalog.apps --out json | jq -e '
      (.["demo/chartapp"]) as $chart
      | (.["demo/containerapp"]) as $container
      | $chart.helmChart.chartName == "demo"
      and $chart.helmChart.chartVersion == "1.2.3"
      and $chart.helmChart.releaseName == "chartapp"
      and $chart.values.replicas == 2
      and ($chart | has("image") | not)
      and $container.image.tag == "1.0.0"
      and $container.ports.http.port == 8080
      and $container.expose.http.target == "ingress"
      and $container.storage.data.size == "1Gi"
      and $container.appFqdn == "containerapp.contract.test"
      and $container.flavor == "small"
      and $container.tags == ["fixture", "contract"]
      and $container.defaults.env.APP_VAR == "1"
      and ($container.secrets.demo.token == "reference")
      and ($container | has("helmChart") | not)
    ' >/dev/null
    # AD-028 Stage C (C2): the Flux engine block reaches the HelmRelease, and
    # the adapter default is preserved where the block is silent.
    cue export ./contract.cue -e contractFlux.adapters.flux.output.apps --out json | jq -e '
      ([.["demo/chartapp"].manifests[] | select(.kind == "HelmRelease")][0].spec) as $hr
      | $hr.interval == "30m"                      # app engine block wins
        and $hr.timeout == "5m"                     # cluster defaults.flux
        and $hr.targetNamespace == "demo"           # cluster defaults.flux
        and $hr.upgrade.cleanupOnFail == true       # app engine block
        and $hr.install.createNamespace == true     # adapter default kept
    ' >/dev/null
    echo "✓ Flux engine block rendered."
    echo "✓ Full-parameter projection validated."

# Validate the kluctl plane projection that the jinja adapter consumes.
# The renderer is kluctl itself, which CI does not have, so the gate asserts the
# one value that decides HOW kluctl gets the chart: with `skipPrePull` set it
# pulls into its own cache; without it, kluctl insists on a project-local
# `.helm-charts/` directory (created only by `kluctl helm-pull`) and dies with
# "can't determine pulled chart dir. No base dir for charts found".
[group('test')]
[no-cd]
kluctl-plane:
    #!/usr/bin/env bash
    set -euo pipefail
    cd {{ _module_dir }}/../test
    # A charted app leaves the plane with complete chart coordinates and a
    # CONCRETE skipPrePull. An optional schema field with a default never
    # survives `cue export`, so silence here means kluctl reads false.
    cue export ./kluctl_plane.cue -e 'kluctlPlane.adapters.kluctl.output.apps.charted.helmChart' --out json | jq -e '
      .repo == "https://helm.cilium.io/"
      and .chartName == "cilium"
      and .chartVersion == "1.20.5"
      and .releaseName == "charted"
      and .skipPrePull == true' >/dev/null
    # The exporter hands kluctl the app dict as the deployment's var map, so the
    # chart block must be a TOP-LEVEL key of that dict: helm-chart.yml reads the
    # var `helmChart`, never `apps.<key>.helmChart`. A chartless app must not
    # emit one (kluctl rejects an empty rendered helm-chart.yml), and an app
    # that asks for the pre-pull path keeps its own value.
    cue export ./kluctl_plane.cue -e 'kluctlPlane.adapters.kluctl.output.apps' --out json | jq -e '
      (.["charted"] | has("helmChart")) and .["charted"].helmChart.skipPrePull == true
      and .["prepulled"].helmChart.skipPrePull == false
      and (.["chartless"] | has("helmChart") | not)' >/dev/null
    echo "✓ Kluctl plane emits a renderable chart block."

    # The chart VALUES must arrive as the `values` var, because that is the field
    # the model and the Flux plane use and the only one the projection emits.
    # helm-values.yml reads `values` (with `context` as the symmetric alias);
    # reading `context` alone installed every chart with its own defaults.
    cue export ./kluctl_plane.cue -e 'kluctlPlane.adapters.kluctl.output.apps' --out json | jq -e '
      .["charted"].values.kubeProxyReplacement == true' >/dev/null
    # No project-level var may shadow the app's map: kluctl merges project vars
    # over deployment vars, and `context: {}` in adapters/kluctl/vars.yml
    # replaced every app's values with an empty map.
    if grep -qE '^(context|kustomize|overlays|secrets):' {{ _module_dir }}/adapters/kluctl/vars.yml; then
        echo "✗ adapters/kluctl/vars.yml declares a var that shadows the app's own map." >&2
        exit 1
    fi
    echo "✓ Kluctl plane values reach the chart, nothing shadows them."

# The kluctl plane end to end on the demo cluster: one `mxc::export --adapters
# kluctl` for a model that carries the three app shapes the plane meets on a real
# cluster, then assert the generated project. kluctl itself is not in CI, so the
# project files are the contract the renderer reads.
#
# The export writes a whole project beside the model, so this gate exports a
# scratch copy: a gate must not leave a project in the repository.
[group('test')]
[no-cd]
kluctl-demo:
    #!/usr/bin/env bash
    set -euo pipefail
    cd {{ GIT_ROOT }}
    demo=mxc/demo/cluster-kluctl
    just -q mxc::test::_ensure-vendor "$demo"
    # Two levels under the mxc checkout, the same depth as demo/<name>: the
    # committed cue.mod symlink to module/ is relative and would miss otherwise.
    # Per process: two suites running at once must not delete each other's copy.
    out=mxc/.build/kluctl-demo.$$
    trap 'rm -rf "$out"' EXIT
    # The model compiles with the committed example binding (bind.cue).
    env -C "$demo" cue vet ./... -c=false
    mkdir -p "$out"
    cp -a "$demo"/. "$out"/
    # A project left by an earlier manual export would hide a broken export.
    rm -rf "$out/.mxc"
    just mxc::export -d "$out" --adapters kluctl
    proj="$out/.mxc/kluctl"

    # Charted app: complete coordinates, the chart values, and a CONCRETE
    # skipPrePull. An optional field's default never survives `cue export`, and
    # an absent key makes kluctl demand a pre-pulled chart dir this project
    # never has.
    yq -e '.apps.traefik.helmChart.chartName == "traefik"' "$proj/vars.yml" >/dev/null
    yq -e '.apps.traefik.helmChart.skipPrePull == true' "$proj/vars.yml" >/dev/null
    yq -e '.apps.traefik.values.deployment.replicas == 1' "$proj/vars.yml" >/dev/null

    # Chart-less app: no chart block, and a resource list that names only the
    # overlay the plane writes. A `helm-rendered.yaml` here points at a file
    # nobody renders.
    yq -e '.apps["network-policies"] | has("helmChart") | not' "$proj/vars.yml" >/dev/null
    yq -e '.apps["network-policies"].kustomize.resources[0] == "overlays/mxc-overlays.yaml"
           and (.apps["network-policies"].kustomize.resources | length) == 1' "$proj/vars.yml" >/dev/null

    # Both-plane app: each plane exports its own copy of the same app. This is
    # the double-claim trap, shown on purpose; one plane may apply at runtime.
    yq -e '.apps.podinfo.helmChart.chartName == "podinfo"' "$proj/vars.yml" >/dev/null

    # One include per kluctl app, and the chartless app gets the chartless
    # template set (kluctl rejects an empty rendered helm-chart.yml).
    # The include file carries jinja braces, so it is not valid YAML: grep.
    test "$(grep -c '^  - path: ' "$proj/apps/deployment.yml")" = 3
    test "$(grep -c '^  - path: ../adapter-chartless' "$proj/apps/deployment.yml")" = 1
    grep -q 'tags: \[infra, traefik\]' "$proj/apps/deployment.yml"
    grep -q 'tags: \[infra, network-policies\]' "$proj/apps/deployment.yml"
    grep -q 'tags: \[infra, podinfo\]' "$proj/apps/deployment.yml"

    # Namespaces first: kluctl does not create them, and a chart in a missing
    # namespace fails the whole deploy.
    yq -e '.deployments[0].path == "namespaces"' "$proj/deployment.yml" >/dev/null
    yq -e '.deployments[1].include == "apps"' "$proj/deployment.yml" >/dev/null
    echo "✓ Kluctl demo cluster exports a renderable project (3 app shapes)."

# A render must never write into the package it renders. mxc::cue::render stages
# a private copy and writes its overlay THERE, so the renders that
# `mxc::export --chunk --jobs N` runs at once never see each other's file. The
# in-tree overlay this replaces failed exactly here: the sibling that had listed
# the directory a moment earlier died with
#   import failed: stat .../zz_flux.<pid>.cue: no such file or directory
[group('test')]
[no-cd]
render-stage:
    #!/usr/bin/env bash
    set -euo pipefail
    pkg=$(realpath {{ _module_dir }}/../demo/cluster-flux)
    just -q mxc::test::_ensure-vendor "$pkg"
    tmp=$(mktemp -d)
    trap 'kill ${watcher:-} 2>/dev/null || true; rm -rf "$tmp"' EXIT
    # Six renders at once over ONE package directory, the shape of
    # `mxc::export --chunk --jobs 6`. The fixture has two Flux apps, so the
    # selectors repeat: the concurrency, not the app count, is what this gate
    # tests.
    sels=(infra/traefik infra/whoami infra/traefik infra/whoami infra/traefik infra/whoami)
    keys=(kube-system/traefik default/whoami kube-system/traefik default/whoami kube-system/traefik default/whoami)
    # Watch the package directory for the whole run. A staged render leaves it
    # untouched, so any overlay visible here means a render wrote in-tree.
    ( while [ ! -e "$tmp/stop" ]; do find "$pkg" -maxdepth 1 -name 'zz_*.cue'; sleep 0.02; done ) > "$tmp/seen" &
    watcher=$!
    pids=()
    i=0
    for sel in "${sels[@]}"; do
        i=$((i + 1))
        just -q mxc::cue::render --dest "$pkg" --plane flux --sel "$sel" \
            --expr adapters.flux.output.apps --fmt json > "$tmp/$i.json" 2> "$tmp/$i.err" &
        pids+=($!)
    done
    fails=0
    for pid in "${pids[@]}"; do wait "$pid" || fails=$((fails + 1)); done
    touch "$tmp/stop"
    wait "$watcher" 2>/dev/null || true
    watcher=
    if [ "$fails" -ne 0 ]; then
        echo "✗ $fails of ${#sels[@]} parallel renders failed:" >&2
        cat "$tmp"/*.err >&2
        exit 1
    fi
    # One app each, and no render printed an error of its own.
    for n in $(seq 1 "${#sels[@]}"); do
        jq -e 'length == 1' "$tmp/$n.json" >/dev/null || { echo "✗ render $n did not select one app: ${sels[$((n - 1))]}" >&2; exit 1; }
        test "$(jq -r 'keys[0]' "$tmp/$n.json")" = "${keys[$((n - 1))]}" || { echo "✗ render $n returned the wrong app for ${sels[$((n - 1))]}" >&2; exit 1; }
        test ! -s "$tmp/$n.err" || { echo "✗ render $n wrote to stderr:" >&2; cat "$tmp/$n.err" >&2; exit 1; }
    done
    # The package directory: no overlay during the run, none after it.
    test ! -s "$tmp/seen" || { echo "✗ an overlay appeared in the package directory:" >&2; cat "$tmp/seen" >&2; exit 1; }
    stray=$(find "$pkg" -maxdepth 1 -name 'zz_*.cue')
    test -z "$stray" || { echo "✗ overlay left behind in the package directory: $stray" >&2; exit 1; }
    echo "✓ Parallel renders stage the package; no overlay enters the cluster directory."

# The alpha gate: the topology gate under its CI name
[group('test')]
[no-cd]
alpha: topology

# Validate the package-split cluster layout against the flat baseline.
# The gate: both layouts compile, one category package compiles alone, and
# the two Flux exports are identical.
[group('test')]
[no-cd]
pkgsplit:
    #!/usr/bin/env bash
    set -euo pipefail
    cd {{ _module_dir }}/../demo
    for d in cluster-pkgsplit cluster-pkgflat; do
        just -q mxc::test::_ensure-vendor "{{ _module_dir }}/../demo/$d"
        (cd "$d" && cue vet ./... -c=false)
    done
    # Package boundaries must not change the result.
    diff <(env -C cluster-pkgsplit cue export . -e adapters.flux.output.apps --out json | jq -S .) \
         <(env -C cluster-pkgflat cue export . -e adapters.flux.output.apps --out json | jq -S .) >/dev/null
    # A category package compiles alone and carries only its own app.
    test "$(env -C cluster-pkgsplit cue export ./apps/cicd -e 'len(apps)' --out json)" = "1"
    # Node data resolves the domain through the location package.
    test "$(env -C cluster-pkgsplit cue export ./nodedata -e data.network.domain --out json)" = '"homelab.lan"'
    echo "✓ Package-split layout validated (identical Flux output, category-scoped compile)."

# Validate the AD-035 Flux chart defaults and kustomize images.
# The gate is `cue vet`: the fixture binds each actual value to its expected
# value, and the rendered HelmRelease is typed by the pinned CRD schema.
[group('test')]
[no-cd]
flux-chart:
    #!/usr/bin/env bash
    set -euo pipefail
    cd {{ _module_dir }}/../test
    cue vet -c ./flux_chart.cue
    echo "✓ Flux chart defaults, kustomize images, and CRD schema validated."

# The full MXC validation & CI test suite.
# Usage: just mxc::test::all [-d/--dest <cluster>]
#   Cluster: -d/--dest flag > MXC_TARGET env > cluster dir in the cwd >
#   mxc-clusters/test > demo/cluster-standalone.
[group('test')]
[no-cd]
all *args="":
    #!/usr/bin/env fish
    set_color blue
    echo "▶ Starting MXC Validation & CI Test Suite..."
    set_color normal

    # Step 1: Validate Core MXC Schemas
    echo ""
    set_color blue
    echo "▶ [Step 1/3] Checking core CUE schema compilation..."
    set_color normal
    pushd {{ _module_dir }}
    and cue vet ./schema/...
    and popd
    if test $status -eq 0
    	set_color green
    	echo "✓ Core CUE schemas compiled successfully."
    	set_color normal
    else
    	set_color red
    	echo "✗ Error: Core CUE schema compilation failed."
    	set_color normal
    	exit 1
    end
    # `; and` chains: the first failing recipe aborts the suite. The old
    # one-command-per-line form ran every step regardless and returned the
    # status of the LAST command, so a red gate could exit 0.
    just mxc::test::defaults-fold; and \
    just mxc::test::chart-boilerplate; and \
    just mxc::test::pkgsplit; and \
    just mxc::test::index; and \
    just mxc::test::flux-chart; and \
    just mxc::test::app-contract; and \
    just mxc::test::kluctl-plane; and \
    just mxc::test::kluctl-demo; and \
    just mxc::test::render-stage; and \
    just mxc::test::alpha; or exit 1

    # Step 2: Validate Curated Docker Compose Schema
    echo ""
    set_color blue
    echo "▶ [Step 2/3] Validating Docker Compose configuration against cue.dev/x/ curated registry..."
    set_color normal
    pushd {{ _module_dir }}/../test
    and cue vet -d '#ComposeConfig' ./validate_compose.cue ./docker-compose.test.yml
    and popd
    if test $status -eq 0
    	set_color green
    	echo "✓ Docker Compose configuration is 100% valid."
    	set_color normal
    else
    	set_color red
    	echo "✗ Error: Docker Compose configuration failed schema validation."
    	set_color normal
    	exit 1
    end

    # Step 2.5: Refuse stray lazy overlays. `mxc::cue::render` writes and
    # removes zz_<plane>.cue files; a leftover file means a crashed run and
    # would make later domain exports load an adapter.
    set -l strays (find "{{ GIT_ROOT }}/mxc-clusters" "{{ GIT_ROOT }}/mxc/demo" -name 'zz_*.cue' 2>/dev/null)
    if test (count $strays) -gt 0
        set_color red
        echo "✗ Error: stray lazy adapter overlays found:" >&2
        printf '  - %s\n' $strays >&2
        echo "  Remove them; they are generated and must not be committed." >&2
        set_color normal
        exit 1
    end

    # Step 3: Validate the target cluster directory.
    # Resolution order: -d/--dest or MXC_TARGET > cluster dir in the cwd >
    # CI test cluster > standalone example.
    argparse --ignore-unknown 'd/dest=' -- (string split -n ' ' -- "{{ args }}"); or exit 1
    set -l DEST "{{ TARGET }}"
    if set -q _flag_d
        set DEST $_flag_d
    else if test -z "$DEST"; or test "$DEST" = "."
        set -l resolved (just -q mxc::_resolve-cluster "" 2>/dev/null)
        if test -n "$resolved"
            set DEST "$resolved"
        end
    end
    if test -z "$DEST"
        if test -d "{{ GIT_ROOT }}/mxc-clusters/test"
            set DEST "mxc-clusters/test"
        else if test -d "{{ _module_dir }}/../demo/cluster-standalone"
            set DEST "demo/cluster-standalone"
        else
            set_color red
            echo "✗ Error: No cluster directory found to validate. Run from a cluster dir or pass -d/--dest <cluster>." >&2
            set_color normal
            exit 1
        end
    end
    echo "  ✓ Validating cluster: $DEST"
    if string match -q 'demo/*' -- "$DEST"
        just -q mxc::test::_ensure-vendor "{{ _module_dir }}/../$DEST"; or exit 1
        pushd "{{ _module_dir }}/../$DEST"
        and cue vet ./... -c=false
        and popd
    else
        just mxc::cue::vet -d "$DEST"
    end
    if test $status -ne 0
        set_color red
        echo "✗ Error: Cluster validation failed ($DEST)."
        set_color normal
        exit 1
    end
    set_color green
    echo "✓ Environment validated successfully ($DEST)."
    set_color normal

    echo ""
    set_color -o green
    echo "🎉 SUCCESS: All Model-X Configuration (MXC) validations passed perfectly!"
    set_color normal
