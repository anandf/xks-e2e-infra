# Shared Civo Kubernetes configuration for every environment.
# Per-env values come from infra-live/<env>/env.hcl.
#
# NOTE: Civo has no spot / preemptible tier, so
# env_vars.locals.use_spot is deliberately ignored here.

locals {
  env_vars   = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  env        = local.env_vars.locals.environment
  size_class = local.env_vars.locals.node_size_class

  regions = {
    dev   = "BOM1"
    test  = "LON1"
    stage = "FRA1"
  }
  region = local.regions[local.env]

  node_sizes_by_size = {
    small  = "g4s.kube.medium"
    medium = "g4s.kube.large"
    large  = "g4s.kube.xlarge"
  }
}

terraform {
  source = "${get_repo_root()}/infra-modules/civo/cks"
}

inputs = {
  region = local.region

  # null takes whatever Civo currently defaults to
  kubernetes_version = null

  # Prefix with "-" to opt out; keeps the cluster bare for e2e
  applications = "-Traefik"

  node_pool_label = "e2e-pool"
  node_size       = local.node_sizes_by_size[local.size_class]
  node_count      = local.env_vars.locals.node_count

  create_default_firewall_rules = true
}
