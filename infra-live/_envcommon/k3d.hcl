# Shared k3d configuration. Only used by infra-live/local/k3d.
#
# Like kind, this overrides the S3 backend from root.hcl with a local one:
# the cluster is containers on one machine, so its state is machine-local and
# does not belong in a shared bucket.
#
# Where kind gives you vanilla upstream Kubernetes (kubeadm), k3d gives you
# k3s - Traefik and ServiceLB on by default, sqlite instead of etcd. That
# makes it the fast local preview of what infra-live/<env>/k3s builds on EC2.

locals {
  env_vars = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  env      = local.env_vars.locals.environment

  # Podman's rootless Docker-compatible socket.
  xdg_runtime_dir = get_env("XDG_RUNTIME_DIR", "/run/user/1000")
  docker_host     = get_env("DOCKER_HOST", "unix://${local.xdg_runtime_dir}/podman/podman.sock")
  docker_sock     = get_env("DOCKER_SOCK", "${local.xdg_runtime_dir}/podman/podman.sock")
}

terraform {
  source = "${get_repo_root()}/infra-modules/local/k3d"

  # The moio/k3d provider reaches the runtime through the standard Docker API
  # client, which reads DOCKER_HOST from its environment. The provider has no
  # setting for it, so it is injected into the terraform process here rather
  # than relying on whatever shell happened to invoke terragrunt.
  extra_arguments "podman_socket" {
    commands = get_terraform_commands_that_need_vars()
    env_vars = {
      DOCKER_HOST = local.docker_host
      DOCKER_SOCK = local.docker_sock
    }
  }
}


inputs = {
  # Pins the Kubernetes version. k3s image tags look like v1.32.1-k3s1.
  k3s_image = "rancher/k3s:v1.32.1-k3s1"

  server_count = 1
  agent_count  = local.env_vars.locals.node_count

  # 6550 is k3d's conventional default. kind does not bind a fixed host port,
  # so the two local clusters can run side by side.
  api_port    = 6550
  api_host_ip = "127.0.0.1"

  # Podman has no default "bridge" network.
  network = "podman"

  # Left empty on purpose: Traefik and ServiceLB are what distinguish k3s from
  # kind, and disabling them would make this unit redundant.
  k3s_extra_args = []

  port_mappings = []
}
