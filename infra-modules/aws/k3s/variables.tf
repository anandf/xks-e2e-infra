variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "region" {
  description = "AWS region. Also consumed by the provider block generated from root.hcl."
  type        = string
  default     = "ap-south-1"
}

variable "k3s_version" {
  description = "INSTALL_K3S_VERSION passed to get.k3s.io, e.g. \"v1.32.1+k3s1\". Empty string takes the k3s stable channel."
  type        = string
  default     = ""
}

variable "k3s_disable" {
  description = "k3s bundled components to disable, e.g. [\"traefik\", \"servicelb\"]. Empty keeps k3s defaults, which is the point of testing against k3s."
  type        = list(string)
  default     = []
}

variable "vpc_cidr" {
  description = "CIDR block for the throwaway e2e VPC."
  type        = string
  default     = "10.1.0.0/16"
}

variable "azs" {
  description = "Availability zones for the public subnets."
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b"]
}

variable "public_subnets" {
  description = "Public subnet CIDRs. Must align 1:1 with var.azs."
  type        = list(string)
  default     = ["10.1.1.0/24", "10.1.2.0/24"]

  validation {
    condition     = length(var.public_subnets) == length(var.azs)
    error_message = "public_subnets must have the same number of entries as azs."
  }
}

variable "server_instance_type" {
  description = "Instance type for the k3s server (control plane)."
  type        = string
  default     = "t3.small"
}

variable "agent_instance_type" {
  description = "Instance type for k3s agents (workers)."
  type        = string
  default     = "t3.medium"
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

variable "use_spot_agents" {
  description = "Run agents on Spot. The server is always on-demand: a reclaimed control plane destroys the whole cluster, where a reclaimed agent only loses a worker."
  type        = bool
  default     = true
}

variable "ssh_public_key_path" {
  description = "Public key registered on the nodes."
  type        = string
  default     = "~/.ssh/id_rsa.pub"
}

variable "ssh_private_key_path" {
  description = "Matching private key, used by the kubeconfig_cmd output to fetch credentials over SSH."
  type        = string
  default     = "~/.ssh/id_rsa"
}

variable "ssh_allowed_cidrs" {
  description = "CIDRs allowed to reach port 22."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "api_allowed_cidrs" {
  description = "CIDRs allowed to reach the Kubernetes API on 6443. Narrow this if your CI has stable egress."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "root_volume_size" {
  description = "Root EBS volume size in GB."
  type        = number
  default     = 20
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}
