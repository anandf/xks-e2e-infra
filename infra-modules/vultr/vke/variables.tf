variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "region" {
  description = "Vultr region slug, e.g. blr (Bangalore), sgp (Singapore), nrt (Tokyo)."
  type        = string
  default     = "blr"
}

variable "kubernetes_version" {
  description = "Exact VKE version string, e.g. \"v1.32.1+1\". Vultr rejects partial versions - check `vultr-cli kubernetes versions`."
  type        = string
  default     = "v1.32.1+1"
}

variable "node_pool_label" {
  description = "Label of the cluster's node pool."
  type        = string
  default     = "e2e-pool"
}

variable "node_plan" {
  description = "Vultr plan slug for pool nodes. Must have at least 1 core and 2 GB memory."
  type        = string
  default     = "vc2-2c-4gb"
}

variable "node_count" {
  description = "Number of nodes in the pool."
  type        = number
  default     = 1
}

variable "ha_controlplanes" {
  description = "Run multiple highly available control planes. Costs more; off for e2e."
  type        = bool
  default     = false
}

variable "enable_firewall" {
  description = "Let Vultr manage a firewall group for the cluster."
  type        = bool
  default     = true
}
