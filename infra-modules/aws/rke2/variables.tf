variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "region" {
  description = "AWS region. Also consumed by the provider block generated from root.hcl."
  type        = string
  default     = "ap-south-1"
}

variable "server_size" {
  description = "Size class from the upstream module's types file (small, medium, large), which sets CPU, memory and disk."
  type        = string
  default     = "small"

  validation {
    condition     = contains(["small", "medium", "large"], var.server_size)
    error_message = "server_size must be one of: small, medium, large."
  }
}

variable "server_image_type" {
  description = "Named OS image from the upstream module's image list. sle-micro-61 is SUSE's own immutable host OS and the distribution RKE2 is built around."
  type        = string
  default     = "sle-micro-61"
}

variable "rke2_version" {
  description = "RKE2 release tag, e.g. \"v1.32.1+rke2r1\". Empty tracks var.rpm_channel instead. Pin it for reproducible e2e runs."
  type        = string
  default     = ""
}

variable "rpm_channel" {
  description = "RPM channel used when rke2_version is empty."
  type        = string
  default     = "stable"

  validation {
    condition     = contains(["stable", "latest", "testing"], var.rpm_channel)
    error_message = "rpm_channel must be one of: stable, latest, testing."
  }
}

variable "install_strategy" {
  description = "How RKE2 is installed on the node. \"rpm\" pulls from SUSE repos on the node; \"tar\" is the air-gapped path and downloads ~2 GB to the Terraform runner first."
  type        = string
  default     = "rpm"

  validation {
    condition     = contains(["rpm", "tar"], var.install_strategy)
    error_message = "install_strategy must be rpm or tar."
  }
}

variable "local_file_strategy" {
  description = "Whether the upstream module downloads release artifacts to the runner. \"skip\" keeps only generated config and is right for the rpm install path."
  type        = string
  default     = "skip"

  validation {
    condition     = contains(["download", "supply", "skip"], var.local_file_strategy)
    error_message = "local_file_strategy must be download, supply or skip."
  }
}

variable "local_file_path" {
  description = "Isolated local directory the upstream module writes config (and, with the tar path, release artifacts) to."
  type        = string
  default     = ""
}

variable "availability_zones" {
  description = "Zones for the generated VPC. Empty discovers every zone in the region."
  type        = list(string)
  default     = []
}

variable "ssh_user" {
  description = "Sudo user created on the node and used to fetch the kubeconfig."
  type        = string
  default     = "rke2"
}

variable "ssh_public_key_path" {
  description = "Public key registered on the node."
  type        = string
  default     = "~/.ssh/id_rsa.pub"
}

variable "ssh_private_key_path" {
  description = "Matching private key, used by the kubeconfig_cmd output."
  type        = string
  default     = "~/.ssh/id_rsa"
}

variable "ssh_allowed_cidrs" {
  description = "CIDRs allowed to reach port 22."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "api_allowed_cidrs" {
  description = "CIDRs allowed to reach the Kubernetes API (6443) and the RKE2 supervisor (9345)."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "setup_timeout" {
  description = "Minutes the upstream module waits for SSH setup."
  type        = number
  default     = 10
}

variable "start_timeout" {
  description = "Minutes to wait for the rke2-server service to report active."
  type        = string
  default     = "5"
}
