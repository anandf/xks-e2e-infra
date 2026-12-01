# Shared configuration for every "<platform>-apps" unit.
#
# An apps unit installs Helm releases onto the cluster that the sibling
# "<platform>" unit built. It is deliberately a separate unit: the helm
# provider needs a kubeconfig at configuration time, and configuring a
# provider from another resource's attributes inside one apply is unreliable.
# Terragrunt resolves the cluster unit's outputs before Terraform starts, so
# here the kubeconfig path is just a string.

locals {
  env_vars = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  env      = local.env_vars.locals.environment

  # "eks-apps" -> "eks"
  unit            = basename(get_terragrunt_dir())
  target_platform = trimsuffix(local.unit, "-apps")

  run_scope = get_env("E2E_RUN_ID", get_env("USER", "local"))

  # Path to a registry pull secret JSON, injected as --set-file.
  pull_secret_file = get_env("PULL_SECRET_FILE", "")

  # Exactly the path root.hcl's pre-destroy hook and scripts/run-e2e.sh use,
  # so all three agree on where a given run's kubeconfig lives.
  kubeconfig_path = "/tmp/kubeconfig-${local.run_scope}-${local.env}-${local.target_platform}"
}

dependency "cluster" {
  config_path = "${get_terragrunt_dir()}/../${local.target_platform}"

  # Lets validate/plan run before the cluster exists.
  mock_outputs = {
    cluster_name   = "mock-cluster"
    kubeconfig_cmd = "true"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
}

terraform {
  source = "${get_repo_root()}/infra-modules/helm/release"

  # Nothing writes the kubeconfig as part of `terragrunt apply` - the cluster
  # module only reports the command that would. Run it here so an apps unit
  # works standalone and under `run --all`, instead of depending on someone
  # having run scripts/run-e2e.sh first.
  #
  # Two things this gets right that the obvious version does not:
  #
  #  1. It FAILS LOUDLY. An earlier version ended in "|| true", so a failed
  #     fetch left a missing or stale kubeconfig and the error surfaced later
  #     as an unrelated-looking helm failure.
  #  2. It writes ATOMICALLY, via a temp file moved into place. kubeconfig_cmd
  #     ends in "> $KUBECONFIG", which truncates the target before the fetch
  #     even runs - so a fetch that then fails would otherwise destroy a
  #     perfectly good kubeconfig and leave an empty file behind.
  before_hook "fetch_kubeconfig" {
    commands = ["plan", "apply"]
    execute = [
      "bash", "-c",
      "set -euo pipefail; KC='${local.kubeconfig_path}'; TMP=\"$KC.tmp\"; trap 'rm -f \"$TMP\"' EXIT; export KUBECONFIG=\"$TMP\"; ${dependency.cluster.outputs.kubeconfig_cmd}; test -s \"$TMP\" || { echo \"kubeconfig fetch produced nothing - is the ../${local.target_platform} cluster up?\" >&2; exit 1; }; mv -f \"$TMP\" \"$KC\"; chmod 600 \"$KC\""
    ]
  }

  # Destroy is the one case that must tolerate a missing cluster: the chart may
  # be getting torn down precisely because the cluster is already gone, and a
  # failed fetch there would wedge the state file.
  before_hook "fetch_kubeconfig_for_destroy" {
    commands = ["destroy"]
    execute = [
      "bash", "-c",
      "export KUBECONFIG='${local.kubeconfig_path}'; ${dependency.cluster.outputs.kubeconfig_cmd} || true"
    ]
  }

  # root.hcl's pre-destroy hook deletes every Service and PVC in the cluster to
  # release cloud load balancers before the cluster itself goes. Destroying an
  # apps unit must NOT do that - the cluster stays up, and it would rip out
  # workloads this unit never owned. Neutralised by overriding it by name.
  before_hook "cleanup_k8s_resources" {
    commands = ["destroy"]
    execute  = ["true"]
  }
}

inputs = {
  kubeconfig_path = local.kubeconfig_path
  cluster_name    = dependency.cluster.outputs.cluster_name

  release_name = "e2e-openshift-gitops"

  # The chart hardcodes `namespace: openshift-gitops` in its templates rather
  # than honouring the release namespace, so the release namespace has to
  # match or Helm creates "e2e" while every manifest targets somewhere else.
  namespace        = "openshift-gitops"
  create_namespace = true

  # Public OCI chart, so the unit applies out of the box. Swap these three for
  # your operator's chart. For OCI, chart_repository is the registry path and
  # chart_name is the chart below it.
  # Three things bite on this registry:
  #
  # 1. quay.io/repository/... is the WEB UI url. The OCI registry path drops
  #    the "repository/" segment. Keeping it returns 401, which reads like an
  #    auth problem but is really a wrong path - the repo is public.
  # 2. chart_version must be the version from Chart.yaml, not the OCI tag.
  #    The helm provider refuses to apply when they differ. Tag "v1.23.0" and
  #    version "1.22.1+602dd10" are the same digest (sha256:ce2b31d4...);
  #    helm maps "+" to "_" to find the tag 1.22.1_602dd10.
  # 3. List real versions with:
  #      helm show chart oci://quay.io/redhat-user-workloads/\
  #        rh-openshift-gitops-tenant/openshift-gitops-operator-chart \
  #        --version <tag>
  chart_repository = "oci://quay.io/anjoseph/"
  chart_name       = "openshift-gitops-operator-chart"
  chart_version    = "1.22.3"

  # Left empty: the previous entries were nginx-ingress values and mean
  # nothing to this chart. Helm accepts unknown --set keys silently, so they
  # would have looked applied while doing nothing.
  set_values = []

  # Extra -f values files, if you want any. Applied before set_file below.
  values_files = compact([get_env("E2E_HELM_VALUES_FILE", "")])

  # --set-file, driven by PULL_SECRET_FILE.
  #
  # This chart renders a kubernetes.io/dockerconfigjson Secret from
  # pullSecret.dockerConfigJson, which defaults to "". Installing without it
  # fails with:
  #
  #   Secret "redhat-registry-pull-secret" is invalid:
  #   data[.dockerconfigjson]: unexpected end of JSON input
  #
  # So point PULL_SECRET_FILE at the pull secret JSON itself - the same file
  # you would pass to `helm --set-file`:
  #
  #   export PULL_SECRET_FILE=~/.docker/redhat-pull-secret.json
  #
  # It cannot go through set_values: Helm's strvals parser splits on "," and
  # "." and rejects the JSON with `key "}}" has no value`.
  #
  # Note that pullSecret.create=false avoids the Secret error but does not
  # make the chart work - the operator image lives on registry.redhat.io, so
  # its pod would sit in ImagePullBackOff and wait=true would then time out.
  set_file_values = local.pull_secret_file != "" ? [
    { name = "pullSecret.dockerConfigJson", path = local.pull_secret_file }
  ] : []

  wait    = true
  atomic  = true
  timeout = 300
}
