
# Local k3s-in-Docker cluster, built with the moio/k3d provider.
#
# Provider choice: there are several community k3d providers and no official
# one. moio/k3d is the most recently published (v0.0.12, Feb 2025). It is a
# single-maintainer dependency, which is the trade-off for readable HCL and
# real Terraform state instead of a wall of shell in a local-exec provisioner.
#
# Runtime: the provider embeds k3d as a library and reaches the container
# runtime through the standard Docker API client, which reads DOCKER_HOST from
# its environment. There is no provider-level setting for it, so Podman's
# socket is injected by _envcommon/k3d.hcl (and exported by
# scripts/run-e2e.sh). Podman has no default "bridge" network, hence
# var.network defaulting to "podman".
#
# Where kind gives you vanilla upstream Kubernetes (kubeadm), this gives you
# k3s - Traefik and ServiceLB on by default, sqlite instead of etcd - which
# makes it the fast local preview of what infra-live/<env>/k3s builds on EC2.

resource "k3d_cluster" "cluster" {
  name    = var.cluster_name
  servers = var.server_count
  agents  = var.agent_count
  image   = var.k3s_image
  network = var.network

  kube_api {
    host_ip   = var.api_host_ip
    host_port = var.api_port
  }

  # Leave ~/.kube/config alone. A run-scoped kubeconfig is written separately
  # through the kubeconfig_cmd output, so an e2e run cannot clobber a real
  # cluster context.
  kubeconfig {
    update_default_kubeconfig = false
    switch_current_context    = false
  }

  dynamic "port" {
    for_each = var.port_mappings
    content {
      container_port = port.value.container_port
      host_port      = port.value.host_port
      node_filters   = port.value.node_filters
    }
  }

  dynamic "k3s" {
    for_each = length(var.k3s_extra_args) > 0 ? [1] : []
    content {
      dynamic "extra_args" {
        for_each = var.k3s_extra_args
        content {
          arg          = extra_args.value.arg
          node_filters = extra_args.value.node_filters
        }
      }
    }
  }
}
