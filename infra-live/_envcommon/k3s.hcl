# Shared self-managed k3s-on-EC2 configuration for every environment.
# Per-env values come from infra-live/<env>/env.hcl.
#
# This is the same cloud as EKS but the opposite end of the spectrum: you own
# the control plane. It exists to catch assumptions that only hold on a managed
# distribution - k3s ships Traefik and ServiceLB by default and uses sqlite
# rather than etcd, and this module deliberately leaves those defaults alone.
#
# The VPC CIDR is 10.1.0.0/16, not EKS's 10.0.0.0/16, so both can run in the
# same account and region without colliding.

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

  server_types_by_size = {
    small  = "t3.small"
    medium = "t3.medium"
    large  = "t3.large"
  }

  agent_types_by_size = {
    small  = "t3.medium"
    medium = "t3.large"
    large  = "m5.large"
  }
}

terraform {
  source = "${get_repo_root()}/infra-modules/aws/k3s"
}

inputs = {
  region = local.region

  # Empty string tracks the k3s stable channel.
  k3s_version = ""

  # Left empty on purpose: Traefik and ServiceLB are what make k3s worth
  # testing against.
  k3s_disable = []

  vpc_cidr       = "10.1.0.0/16"
  azs            = local.azs_by_region[local.region]
  public_subnets = ["10.1.1.0/24", "10.1.2.0/24"]

  server_instance_type = local.server_types_by_size[local.size_class]
  agent_instance_type  = local.agent_types_by_size[local.size_class]
  agent_count          = local.env_vars.locals.node_count

  # Only agents follow the env spot policy; the server is always on-demand.
  use_spot_agents = local.env_vars.locals.use_spot

  ssh_public_key_path  = get_env("E2E_SSH_PUBLIC_KEY", "~/.ssh/id_rsa.pub")
  ssh_private_key_path = get_env("E2E_SSH_PRIVATE_KEY", "~/.ssh/id_rsa")

  # Wide open by default so CI runners can reach the API. Narrow both of these
  # if your runners have a stable egress range.
  ssh_allowed_cidrs = ["0.0.0.0/0"]
  api_allowed_cidrs = ["0.0.0.0/0"]

  root_volume_size = 20

  tags = {
    purpose     = "e2e"
    environment = local.env
    managed     = "terragrunt"
  }
}
