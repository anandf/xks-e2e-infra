# Shared RKE2 configuration for every environment.
# Per-env values come from infra-live/<env>/env.hcl.
#
# RKE2 is SUSE's supported Kubernetes distribution. There is no managed RKE2
# service from SUSE or any hyperscaler - Rancher Prime is self-hosted - so this
# builds the node from scratch via Rancher's own terraform-aws-rke2 module.
#
# How it differs from the other two AWS units:
#   eks   managed control plane, AWS VPC CNI
#   k3s   self-managed, flannel, Traefik + ServiceLB, sqlite
#   rke2  self-managed, Canal CNI, CIS-hardened defaults, etcd, SLE Micro host
#
# NOTE: this is a single-node cluster. The upstream module manages one node,
# and an RKE2 server schedules workloads by default. env_vars.locals.node_count
# and use_spot are therefore both ignored here.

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
}

terraform {
  source = "${get_repo_root()}/infra-modules/aws/rke2"
}

inputs = {
  region             = local.region
  availability_zones = local.azs_by_region[local.region]

  # The upstream module's own size classes line up with node_size_class.
  server_size = local.size_class

  # SUSE's immutable host OS, which is what RKE2 is built around.
  server_image_type = "sle-micro-61"

  # Empty tracks the stable RPM channel. Pin this for reproducible runs -
  # tags look like "v1.32.1+rke2r1". Worth pinning deliberately: ingress-nginx
  # went EOL in March 2026 and RKE2 v1.36+ ships Traefik as the default
  # ingress for new clusters, so the bundled components move between releases.
  rke2_version = ""
  rpm_channel  = "stable"

  # rpm installs from SUSE repos on the node, so nothing is downloaded to the
  # runner. Switching to "tar" (air-gapped) also needs local_file_strategy
  # set to "download" and ~2 GB free in local_file_path.
  install_strategy    = "rpm"
  local_file_strategy = "skip"

  ssh_user             = "rke2"
  ssh_public_key_path  = get_env("E2E_SSH_PUBLIC_KEY", "~/.ssh/id_rsa.pub")
  ssh_private_key_path = get_env("E2E_SSH_PRIVATE_KEY", "~/.ssh/id_rsa")

  # Wide open by default so CI runners can reach the API. Narrow both if your
  # runners have a stable egress range.
  ssh_allowed_cidrs = ["0.0.0.0/0"]
  api_allowed_cidrs = ["0.0.0.0/0"]

  setup_timeout = 10
  start_timeout = "5"
}
