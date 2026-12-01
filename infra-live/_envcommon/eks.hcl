# Shared EKS configuration for every environment.
# Per-env values come from infra-live/<env>/env.hcl.

locals {
  env_vars   = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  env        = local.env_vars.locals.environment
  size_class = local.env_vars.locals.node_size_class

  regions = {
    dev   = "ap-south-1"
    test  = "ap-southeast-1"
    stage = "ap-northeast-1"
  }
  region = local.regions[local.env]

  azs_by_region = {
    "ap-south-1"     = ["ap-south-1a", "ap-south-1b"]
    "ap-southeast-1" = ["ap-southeast-1a", "ap-southeast-1b"]
    "ap-northeast-1" = ["ap-northeast-1a", "ap-northeast-1c"]
  }

  instance_types_by_size = {
    small  = ["t3.medium", "t3a.medium"]
    medium = ["t3.large", "t3a.large"]
    large  = ["m5.large", "m5a.large", "m6i.large"]
  }
}

terraform {
  source = "${get_repo_root()}/infra-modules/aws/eks"
}

inputs = {
  region             = local.region
  kubernetes_version = "1.32"

  vpc_cidr           = "10.0.0.0/16"
  azs                = local.azs_by_region[local.region]
  public_subnets     = ["10.0.1.0/24", "10.0.2.0/24"]
  enable_nat_gateway = false

  endpoint_public_access = true

  node_group_name = "e2e"
  capacity_type   = local.env_vars.locals.use_spot ? "SPOT" : "ON_DEMAND"
  instance_types  = local.instance_types_by_size[local.size_class]
  min_size        = local.env_vars.locals.min_size
  max_size        = local.env_vars.locals.max_size
  desired_size    = local.env_vars.locals.desired_size

  tags = {
    purpose     = "e2e"
    environment = local.env
    managed     = "terragrunt"
  }
}
