
# Local Kubernetes-in-Docker cluster, built with the tehcyx/kind provider.
#
# Runtime caveat: the provider cannot be told which container runtime to use -
# see the container_runtime variable. On a host with Podman and no Docker it
# lands on Podman through kind's own auto-detection, which is what the local
# environment relies on. scripts/run-e2e.sh checks Podman is working first.

resource "kind_cluster" "cluster" {
  name           = var.cluster_name
  node_image     = var.node_image
  wait_for_ready = var.wait_for_ready

  # Without this the provider merges into ~/.kube/config. Terraform does not
  # expand "~" on its own, hence pathexpand.
  kubeconfig_path = pathexpand(var.kubeconfig_path)

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"


    node {
      role = "control-plane"

      dynamic "extra_port_mappings" {
        for_each = var.extra_port_mappings
        content {
          container_port = extra_port_mappings.value.container_port
          host_port      = extra_port_mappings.value.host_port
          listen_address = extra_port_mappings.value.listen_address
          protocol       = extra_port_mappings.value.protocol
        }
      }
    }

    # Dynamic worker nodes driven by var.worker_count
    dynamic "node" {
      for_each = range(var.worker_count)
      content {
        role = "worker"
      }
    }
  }
}