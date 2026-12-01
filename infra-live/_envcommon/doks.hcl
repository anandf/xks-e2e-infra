# Shared DOKS configuration for every environment.
# Per-env values come from infra-live/<env>/env.hcl.
#
# NOTE: DigitalOcean has no spot / preemptible tier, so
# env_vars.locals.use_spot is deliberately ignored here.

locals {
  env_vars   = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  env        = local.env_vars.locals.environment
  size_class = local.env_vars.locals.node_size_class

  regions = {
    dev   = "blr1"
    test  = "sgp1"
    stage = "fra1"
  }
  region = local.regions[local.env]

  node_sizes_by_size = {
    small  = "s-2vcpu-4gb"
    medium = "s-4vcpu-8gb"
    large  = "s-8vcpu-16gb"
  }
}

terraform {
  source = "${get_repo_root()}/infra-modules/digitalocean/doks"
}

inputs = {
  region = local.region

  # null tracks whatever DOKS currently reports as latest
  kubernetes_version = null

  node_pool_name = "e2e-pool"
  node_size      = local.node_sizes_by_size[local.size_class]
  node_count     = local.env_vars.locals.node_count

  destroy_all_associated_resources = true

  tags = ["e2e", "env-${local.env}", "terragrunt"]
}
