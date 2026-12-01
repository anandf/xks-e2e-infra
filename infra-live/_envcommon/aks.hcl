# Shared AKS configuration for every environment.
# Per-env values come from infra-live/<env>/env.hcl.

locals {
  env_vars   = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  env        = local.env_vars.locals.environment
  size_class = local.env_vars.locals.node_size_class

  locations = {
    dev   = "centralindia"
    test  = "southeastasia"
    stage = "japaneast"
  }
  location = local.locations[local.env]

  vm_sizes_by_size = {
    small  = "Standard_B2s"
    medium = "Standard_D2s_v5"
    large  = "Standard_D4s_v5"
  }
}

terraform {
  source = "${get_repo_root()}/infra-modules/azure/aks"
}

inputs = {
  location = local.location
  sku_tier = "Free"

  node_pool_name = "default"
  vm_size        = local.vm_sizes_by_size[local.size_class]
  spot_max_price = -1

  # Azure forbids a Spot default pool - the default pool is the System pool and
  # must be Regular. Spot therefore means "one small Regular system node plus a
  # Spot user pool", not "the same nodes, cheaper".
  #
  # Two consequences worth knowing before trusting this in dev:
  #   1. It ADDS a node rather than replacing one, so a 1-node dev cluster goes
  #      to 2 and gets slightly MORE expensive. It only pays off from ~2 workers.
  #   2. AKS taints the Spot pool kubernetes.azure.com/scalesetpriority=spot
  #      :NoSchedule, so e2e pods land on the system pool unless they tolerate
  #      it. Set spot_node_count = 0 in the leaf unit to opt out per env.
  system_node_count = local.env_vars.locals.use_spot ? 1 : local.env_vars.locals.node_count
  spot_node_count   = local.env_vars.locals.use_spot ? local.env_vars.locals.node_count : 0

  tags = {
    purpose     = "e2e"
    environment = local.env
    managed     = "terragrunt"
  }
}
