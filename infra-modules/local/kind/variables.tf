variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "container_runtime" {
  description = <<-DESC
    Runtime for the kind CLI in the kubeconfig_cmd output only.

    It does NOT control which runtime the cluster is built on. The tehcyx/kind
    provider calls kind's library entry point cluster.NewProvider() with no
    runtime option (still true as of v0.13.0), and kind's DetectNodeProvider()
    probes docker, then nerdctl, then podman. KIND_EXPERIMENTAL_PROVIDER is
    read by the kind CLI, not the library, so the provider cannot be told to
    use Podman - it lands there only when Docker is absent.
  DESC
  type        = string
  default     = "podman"

  validation {
    condition     = contains(["podman", "docker", "nerdctl", ""], var.container_runtime)
    error_message = "container_runtime must be podman, docker, nerdctl, or empty to auto-detect."
  }
}

variable "node_image" {
  description = "kindest/node image, which pins the Kubernetes version."
  type        = string
  default     = "kindest/node:v1.32.0"
}

variable "worker_count" {
  description = "Worker nodes alongside the control plane. 0 gives a one-node cluster."
  type        = number
  default     = 1

  validation {
    condition     = var.worker_count >= 0
    error_message = "worker_count cannot be negative."
  }
}

variable "kubeconfig_path" {
  description = "Where kind writes the kubeconfig. Without this the provider merges into ~/.kube/config and clobbers your real cluster context."
  type        = string
}

variable "wait_for_ready" {
  description = "Block until the control plane reports ready before finishing apply."
  type        = bool
  default     = true
}

variable "extra_port_mappings" {
  description = "Host->container port mappings on the control plane node, for reaching NodePort services from the host."
  type = list(object({
    container_port = number
    host_port      = number
    # main.tf reads both of these, so they have to exist on the type.
    # Optional with defaults keeps existing callers working unchanged.
    listen_address = optional(string, "0.0.0.0")
    protocol       = optional(string, "TCP")
  }))
  default = []
}
