variable "cluster_name" {
  description = "Unique, run-scoped cluster name. Injected by root.hcl."
  type        = string
}

variable "project_id" {
  description = "GCP project ID. Also consumed by the provider block generated from root.hcl."
  type        = string
}

variable "region" {
  description = "GCP region. Also consumed by the provider block generated from root.hcl."
  type        = string
  default     = "asia-south1"
}

variable "zone" {
  description = "Zone for the cluster. A single zone keeps the control plane on the free tier."
  type        = string
  default     = "asia-south1-a"
}

variable "node_service_account" {
  description = <<-DESC
    Service account the node VMs run as. Empty means the Compute Engine
    default SA (PROJECT_NUMBER-compute@developer.gserviceaccount.com), which
    usually carries project Editor - broad for an e2e cluster, especially
    combined with the cloud-platform oauth scope below.

    Whichever SA is used, the identity running Terraform needs
    roles/iam.serviceAccountUser on it, or cluster creation fails with
    "The user does not have access to service account ...".
  DESC
  type        = string
  default     = ""
}

variable "create_default_node_pool" {
  description = <<-DESC
    Whether to create GKE's throwaway default node pool and immediately
    delete it.

    true (the default) is the long-standing pattern: initial_node_count = 1
    plus remove_default_node_pool = true. That transient pool always runs as
    the Compute Engine default SA, so Terraform's identity needs
    roles/iam.serviceAccountUser on it even though the pool lives seconds.

    false skips the default pool entirely, which avoids that grant. It needs
    GKE 1.36.4-gke.1469000 or newer; on older versions cluster creation
    fails outright.
  DESC
  type        = bool
  default     = true
}

variable "node_pool_name" {
  description = "Name of the node pool attached to the cluster."
  type        = string
  default     = "spot-pool"
}

variable "node_count" {
  description = "Number of nodes in the node pool."
  type        = number
  default     = 1
}

variable "machine_type" {
  description = "GCE machine type for node pool VMs."
  type        = string
  default     = "e2-medium"
}

variable "use_spot" {
  description = "Run node pool VMs as Spot instances to cut e2e cost."
  type        = bool
  default     = true
}

variable "oauth_scopes" {
  description = "OAuth scopes granted to node VMs."
  type        = list(string)
  default     = ["https://www.googleapis.com/auth/cloud-platform"]
}

variable "deletion_protection" {
  description = "Must stay false so e2e teardown can destroy the cluster."
  type        = bool
  default     = false
}

variable "labels" {
  description = "Resource labels applied to node pool VMs."
  type        = map(string)
  default     = {}
}
