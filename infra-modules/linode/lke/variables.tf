variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "region" {
  description = "Linode region slug, e.g. ap-west (Mumbai), ap-south (Singapore), ap-northeast (Tokyo)."
  type        = string
  default     = "ap-west"
}

variable "kubernetes_version" {
  description = "LKE Kubernetes version, e.g. \"1.32\". Required by the API - there is no \"latest\" sentinel."
  type        = string
  default     = "1.32"
}

variable "node_type" {
  description = "Linode instance type for pool nodes."
  type        = string
  default     = "g6-standard-2"
}

variable "node_count" {
  description = "Number of nodes in the pool."
  type        = number
  default     = 1
}

variable "tags" {
  description = "Tags applied to the cluster."
  type        = list(string)
  default     = []
}
