variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "k3s_image" {
  description = "rancher/k3s image, which pins the Kubernetes version."
  type        = string
  default     = "rancher/k3s:v1.32.1-k3s1"
}

variable "server_count" {
  description = "Number of k3s server (control plane) nodes. More than 1 switches k3d to embedded etcd."
  type        = number
  default     = 1

  validation {
    condition     = var.server_count >= 1
    error_message = "server_count must be at least 1."
  }
}

variable "agent_count" {
  description = "Number of k3s agent nodes. 0 gives a single-node cluster that schedules on the server."
  type        = number
  default     = 1

  validation {
    condition     = var.agent_count >= 0
    error_message = "agent_count cannot be negative."
  }
}

variable "api_port" {
  description = "Host port the Kubernetes API is published on. Must not collide with another local cluster."
  type        = number
  default     = 6550
}

variable "api_host_ip" {
  description = "Address the Kubernetes API listens on."
  type        = string
  default     = "127.0.0.1"
}

variable "network" {
  description = "Container network to join. Podman has no default \"bridge\" network, so this is \"podman\" rather than empty."
  type        = string
  default     = "podman"
}

variable "port_mappings" {
  description = "Ports published from node containers to the host, for reaching Services from outside the cluster."
  type = list(object({
    container_port = number
    host_port      = number
    node_filters   = optional(list(string), ["loadbalancer"])
  }))
  default = []
}

variable "k3s_extra_args" {
  description = "Extra arguments passed to k3s itself, e.g. {arg = \"--disable=traefik\", node_filters = [\"server:*\"]}."
  type = list(object({
    arg          = string
    node_filters = optional(list(string), ["server:*"])
  }))
  default = []
}
