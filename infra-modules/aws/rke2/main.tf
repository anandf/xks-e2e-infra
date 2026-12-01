# RKE2 — SUSE's supported Kubernetes distribution — on EC2, via Rancher's own
# terraform-aws-rke2 module.
#
# Scope: this provisions a SINGLE RKE2 server node. The upstream module manages
# one node, not a cluster; multi-node means instantiating it again per agent
# with config_join_strategy = "join" plus the join_url and join_token outputs
# exposed below. An RKE2 server schedules workloads by default, so one node is
# a usable cluster and is the cheap, fast shape an e2e run wants.
#
# There is no managed RKE2 service from SUSE or any hyperscaler, so unlike the
# eks/gke/aks modules there is nothing to call an API for - the node is built
# and configured from scratch.

locals {
  # Keep artifacts out of .terragrunt-cache so they survive a cache wipe.
  local_file_path = var.local_file_path != "" ? var.local_file_path : "/tmp/rke2-${var.cluster_name}"
}

module "rke2" {
  source  = "rancher/rke2/aws"
  version = "~> 3.0"

  project_name        = var.cluster_name
  project_admin_cidrs = var.api_allowed_cidrs
  project_vpc_zones   = var.availability_zones
  project_vpc_type    = "ipv4"
  project_vpc_public  = true

  # An e2e cluster is reached directly; a load balancer, Route53 record and
  # ACME certificate are all cost and latency with nothing to show for them.
  project_load_balancer_use_strategy  = "skip"
  project_domain_use_strategy         = "skip"
  project_domain_cert_use_strategy    = "skip"
  server_indirect_access_use_strategy = "skip"

  server_use_strategy       = "create"
  server_name               = "${var.cluster_name}-server"
  server_type               = var.server_size
  server_image_use_strategy = "find"
  server_image_type         = var.server_image_type

  server_direct_access_use_strategy = "ssh"

  server_access_addresses = {
    ssh = {
      port      = 22
      protocol  = "tcp"
      cidrs     = var.ssh_allowed_cidrs
      ip_family = "ipv4"
    }
    kubeapi = {
      port      = 6443
      protocol  = "tcp"
      cidrs     = var.api_allowed_cidrs
      ip_family = "ipv4"
    }
    # RKE2 registers nodes on 9345, not 6443 like k3s. Open it so an agent
    # instantiation of this module can join without a security group change.
    supervisor = {
      port      = 9345
      protocol  = "tcp"
      cidrs     = var.api_allowed_cidrs
      ip_family = "ipv4"
    }
  }

  server_user = {
    user                     = var.ssh_user
    aws_keypair_use_strategy = "create"
    ssh_key_name             = "${var.cluster_name}-key"
    public_ssh_key           = file(pathexpand(var.ssh_public_key_path))
    user_workfolder          = "/home/${var.ssh_user}"
    timeout                  = var.setup_timeout
  }

  install_use_strategy    = var.install_strategy
  install_rpm_channel     = var.rpm_channel
  install_rke2_version    = var.rke2_version
  install_role            = "server"
  install_start           = true
  install_start_timeout   = var.start_timeout
  local_file_use_strategy = var.local_file_strategy
  local_file_path         = local.local_file_path

  config_use_strategy = "default"
  retrieve_kubeconfig = true
}
