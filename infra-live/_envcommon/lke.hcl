# Shared Linode LKE configuration for every environment.
# Per-env values come from infra-live/<env>/env.hcl.
#
# NOTE: Linode has no spot tier, so env_vars.locals.use_spot is ignored here.

locals {
  env_vars   = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  env        = local.env_vars.locals.environment
  size_class = local.env_vars.locals.node_size_class

  regions = {
    dev   = "ap-west"      # Mumbai
    test  = "ap-south"     # Singapore
    stage = "ap-northeast" # Tokyo
  }
  region = local.regions[local.env]

  node_types_by_size = {
    small  = "g6-standard-2" # 2 vCPU / 4 GB
    medium = "g6-standard-4" # 4 vCPU / 8 GB
    large  = "g6-standard-6" # 6 vCPU / 16 GB
  }
}

terraform {
  source = "${get_repo_root()}/infra-modules/linode/lke"
}

inputs = {
  region = local.region

  # LKE has no "latest" sentinel; the API requires an explicit version.
  kubernetes_version = "1.32"

  node_type  = local.node_types_by_size[local.size_class]
  node_count = local.env_vars.locals.node_count

  tags = ["e2e", "env-${local.env}", "terragrunt"]
}
