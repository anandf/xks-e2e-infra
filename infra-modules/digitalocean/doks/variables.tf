variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "region" {
  description = "DigitalOcean region slug, e.g. blr1, nyc1, sgp1."
  type        = string
  default     = "blr1"
}

variable "kubernetes_version" {
  description = "Exact DOKS version slug. Leave null to track the latest available version."
  type        = string
  default     = null
}

variable "node_pool_name" {
  description = "Name of the cluster's node pool."
  type        = string
  default     = "e2e-pool"
}

variable "node_size" {
  description = "Droplet size slug for node pool nodes."
  type        = string
  default     = "s-2vcpu-4gb"
}

variable "node_count" {
  description = "Number of nodes in the node pool."
  type        = number
  default     = 1
}

variable "destroy_all_associated_resources" {
  description = "Also delete load balancers and volumes on destroy so e2e teardown leaves nothing behind."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags applied to the cluster."
  type        = list(string)
  default     = []
}
