# Shared GKE configuration for every environment.
# Per-env values come from infra-live/<env>/env.hcl.

locals {
  env_vars   = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  env        = local.env_vars.locals.environment
  size_class = local.env_vars.locals.node_size_class

  regions = {
    dev   = "asia-south1"
    test  = "asia-southeast1"
    stage = "asia-northeast1"
  }
  region = local.regions[local.env]

  # A single zone keeps the control plane on the free tier.
  zone = "${local.region}-a"

  machine_types_by_size = {
    small  = "e2-medium"
    medium = "e2-standard-2"
    large  = "e2-standard-4"
  }
}

terraform {
  source = "${get_repo_root()}/infra-modules/gcp/gke"
}

inputs = {
  project_id = get_env("GCP_PROJECT_ID", "")
  region     = local.region
  zone       = local.zone

  # Both default to the legacy-compatible behaviour. See the module variables:
  #   GKE_NODE_SERVICE_ACCOUNT  run nodes as your own SA instead of the
  #                             over-privileged Compute Engine default
  #   GKE_SKIP_DEFAULT_POOL=1   skip the throwaway default pool entirely,
  #                             which removes the iam.serviceAccountUser
  #                             requirement (needs GKE 1.36.4-gke.1469000+)
  node_service_account     = get_env("GKE_NODE_SERVICE_ACCOUNT", "")
  create_default_node_pool = get_env("GKE_SKIP_DEFAULT_POOL", "") == "" ? true : false

  node_pool_name = "e2e-pool"
  node_count     = local.env_vars.locals.node_count
  machine_type   = local.machine_types_by_size[local.size_class]
  use_spot       = local.env_vars.locals.use_spot
  oauth_scopes   = ["https://www.googleapis.com/auth/cloud-platform"]

  deletion_protection = false

  labels = {
    purpose     = "e2e"
    environment = local.env
    managed     = "terragrunt"
  }
}
