# Shared Vultr VKE configuration for every environment.
# Per-env values come from infra-live/<env>/env.hcl.
#
# NOTE: Vultr has no spot tier, so env_vars.locals.use_spot is ignored here.

locals {
  env_vars   = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  env        = local.env_vars.locals.environment
  size_class = local.env_vars.locals.node_size_class

  regions = {
    dev   = "blr" # Bangalore
    test  = "sgp" # Singapore
    stage = "nrt" # Tokyo
  }
  region = local.regions[local.env]

  node_plans_by_size = {
    small  = "vc2-2c-4gb"  # 2 vCPU / 4 GB
    medium = "vc2-4c-8gb"  # 4 vCPU / 8 GB
    large  = "vc2-6c-16gb" # 6 vCPU / 16 GB
  }
}

terraform {
  source = "${get_repo_root()}/infra-modules/vultr/vke"
}

inputs = {
  region = local.region

  # Vultr rejects partial versions - this must be an exact string.
  # List valid values with: vultr-cli kubernetes versions
  kubernetes_version = "v1.32.1+1"

  node_pool_label = "e2e-pool"
  node_plan       = local.node_plans_by_size[local.size_class]
  node_count      = local.env_vars.locals.node_count

  ha_controlplanes = false
  enable_firewall  = true
}
