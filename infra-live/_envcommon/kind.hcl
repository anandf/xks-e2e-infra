# Shared kind configuration. Only used by infra-live/local/kind.
#
# This unit overrides the S3 backend from root.hcl with a local one. A kind
# cluster is containers on one machine, so its state is machine-local:
# putting it in the shared bucket would let two runs that happen to share an
# E2E_RUN_ID stomp on state describing containers neither can see.

locals {
  env_vars = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  env      = local.env_vars.locals.environment
}

terraform {
  source = "${get_repo_root()}/infra-modules/local/kind"
}


inputs = {
  # Affects the kubeconfig_cmd output only. The provider builds the cluster on
  # whatever kind auto-detects - Podman here, because Docker is not installed.
  container_runtime = "podman"

  # Pins the Kubernetes version. Bump deliberately - kind images are tied to
  # a kind release, so an arbitrary tag may not exist.
  node_image = "kindest/node:v1.32.0"

  worker_count   = local.env_vars.locals.node_count
  wait_for_ready = true

  # Mirrors the path root.hcl's pre-destroy hook and scripts/run-e2e.sh use.
  kubeconfig_path = "/tmp/kubeconfig-${get_env("E2E_RUN_ID", get_env("USER", "local"))}-${local.env}-kind"

  extra_port_mappings = []
}
