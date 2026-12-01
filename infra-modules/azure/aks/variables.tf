variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "location" {
  description = "Azure region for the resource group and AKS cluster."
  type        = string
  default     = "centralindia"
}

variable "sku_tier" {
  description = "AKS control plane SKU tier. 'Free' has no uptime SLA but costs nothing."
  type        = string
  default     = "Free"

  validation {
    condition     = contains(["Free", "Standard", "Premium"], var.sku_tier)
    error_message = "sku_tier must be one of: Free, Standard, Premium."
  }
}

variable "node_pool_name" {
  description = "Name of the default node pool. Must be alphanumeric and <= 12 chars."
  type        = string
  default     = "default"
}

variable "system_node_count" {
  description = "Nodes in the default (System) pool. Azure requires this pool to be Regular priority, so it is never Spot."
  type        = number
  default     = 1

  validation {
    condition     = var.system_node_count >= 1
    error_message = "AKS requires at least one node in the system pool."
  }
}

variable "spot_node_count" {
  description = "Nodes in an additional Spot (User) pool. 0 creates no Spot pool. Azure taints this pool, so workloads need a matching toleration to land on it."
  type        = number
  default     = 0

  validation {
    condition     = var.spot_node_count >= 0
    error_message = "spot_node_count cannot be negative."
  }
}

variable "vm_size" {
  description = "Azure VM size for both node pools."
  type        = string
  default     = "Standard_B2s"
}

variable "spot_max_price" {
  description = "Max price per Spot node. -1 means pay up to the on-demand price."
  type        = number
  default     = -1
}

variable "tags" {
  description = "Tags applied to all AKS resources."
  type        = map(string)
  default     = {}
}
