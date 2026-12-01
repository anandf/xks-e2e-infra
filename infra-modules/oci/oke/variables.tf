variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "compartment_ocid" {
  description = "OCID of the compartment to create the cluster in. Usually supplied via TF_VAR_compartment_ocid."
  type        = string
}

variable "region" {
  description = "OCI region. Also consumed by the provider block generated from root.hcl."
  type        = string
  default     = "ap-hyderabad-1"
}

variable "cluster_type" {
  description = "OKE cluster type. 'basic' has no control plane charge."
  type        = string
  default     = "basic"

  validation {
    condition     = contains(["basic", "enhanced"], var.cluster_type)
    error_message = "cluster_type must be basic or enhanced."
  }
}

variable "cni_type" {
  description = "Cluster CNI. 'flannel' avoids VCN-native IP exhaustion on small subnets."
  type        = string
  default     = "flannel"
}

variable "control_plane_is_public" {
  description = "Expose the OKE API server publicly so CI can reach it."
  type        = bool
  default     = true
}

variable "create_nat_gateway" {
  description = "NAT gateways are billed hourly; keep off for short-lived e2e runs."
  type        = bool
  default     = false
}

variable "create_bastion" {
  description = "Create a bastion host. Not needed for a public control plane."
  type        = bool
  default     = false
}

variable "create_operator" {
  description = "Create an operator host. Not needed for a public control plane."
  type        = bool
  default     = false
}

variable "use_spot" {
  description = "Run worker pools on OCI preemptible capacity (~50% cheaper, reclaimable)."
  type        = bool
  default     = false
}

variable "preserve_boot_volume_on_preempt" {
  description = "Keep the boot volume when OCI reclaims a preemptible node. Pointless for throwaway e2e nodes."
  type        = bool
  default     = false
}

variable "worker_pools" {
  description = "Map of OKE worker pool definitions passed straight to the upstream module."
  type        = any

  default = {
    e2e-pool = {
      shape            = "VM.Standard.A1.Flex"
      ocpus            = 2
      memory           = 8
      size             = 1
      boot_volume_size = 50
    }
  }
}
