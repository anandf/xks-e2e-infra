variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "region" {
  description = "AWS region. Also consumed by the provider block generated from root.hcl."
  type        = string
  default     = "ap-south-1"
}

variable "kubernetes_version" {
  description = "EKS control plane Kubernetes version."
  type        = string
  default     = "1.32"
}

variable "vpc_cidr" {
  description = "CIDR block for the throwaway e2e VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "azs" {
  description = "Availability zones to spread public subnets across."
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b"]
}

variable "public_subnets" {
  description = "Public subnet CIDRs. Must align 1:1 with var.azs."
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]

  validation {
    condition     = length(var.public_subnets) == length(var.azs)
    error_message = "public_subnets must have the same number of entries as azs."
  }
}

variable "enable_nat_gateway" {
  description = "NAT gateways are billed hourly; keep off for short-lived e2e runs."
  type        = bool
  default     = false
}

variable "endpoint_public_access" {
  description = "Expose the EKS API server publicly so CI can reach it."
  type        = bool
  default     = true
}

variable "node_group_name" {
  description = "Key of the single EKS managed node group."
  type        = string
  default     = "spot"
}

variable "capacity_type" {
  description = "EKS managed node group capacity type."
  type        = string
  default     = "SPOT"

  validation {
    condition     = contains(["SPOT", "ON_DEMAND"], var.capacity_type)
    error_message = "capacity_type must be SPOT or ON_DEMAND."
  }
}

variable "instance_types" {
  description = "Candidate instance types for the node group. More types = better Spot fill rate."
  type        = list(string)
  default     = ["t3.medium", "t3a.medium"]
}

variable "min_size" {
  description = "Minimum node count."
  type        = number
  default     = 1
}

variable "max_size" {
  description = "Maximum node count."
  type        = number
  default     = 2
}

variable "desired_size" {
  description = "Desired node count at creation."
  type        = number
  default     = 1
}

variable "tags" {
  description = "Tags applied to the VPC and EKS resources."
  type        = map(string)
  default     = {}
}
