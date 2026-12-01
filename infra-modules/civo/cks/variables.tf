variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "region" {
  description = "Civo region, e.g. BOM1, LON1, NYC1. Also consumed by the provider block generated from root.hcl."
  type        = string
  default     = "BOM1"
}

variable "kubernetes_version" {
  description = "Exact Civo Kubernetes version. Leave null to take the Civo default."
  type        = string
  default     = null
}

variable "applications" {
  description = "Civo marketplace apps. Prefix with '-' to opt out, e.g. '-Traefik' for a bare cluster."
  type        = string
  default     = "-Traefik"
}

variable "node_pool_label" {
  description = "Label of the cluster's node pool."
  type        = string
  default     = "e2e-pool"
}

variable "node_size" {
  description = "Civo instance size for node pool nodes."
  type        = string
  default     = "g4s.kube.medium"
}

variable "node_count" {
  description = "Number of nodes in the node pool."
  type        = number
  default     = 1
}

variable "create_default_firewall_rules" {
  description = "Let Civo open the default ingress rules on the cluster firewall."
  type        = bool
  default     = true
}
