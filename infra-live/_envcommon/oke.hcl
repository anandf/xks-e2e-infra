# Shared OKE configuration for every environment.
# Per-env values come from infra-live/<env>/env.hcl.
#
# OCI preemptible capacity is wired up, so use_spot applies here: worker pools
# run preemptible in dev and test (~50% cheaper, reclaimable) and on-demand in
# stage. The control plane is managed by OCI and is unaffected either way.
#
# compartment_ocid is intentionally absent: supply it via
# TF_VAR_compartment_ocid so the OCID stays out of version control.

locals {
  env_vars   = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  env        = local.env_vars.locals.environment
  size_class = local.env_vars.locals.node_size_class

  regions = {
    dev   = "ap-hyderabad-1"
    test  = "ap-singapore-1"
    stage = "ap-tokyo-1"
  }
  region = local.regions[local.env]

  # VM.Standard.A1.Flex is shape-flexible, so size maps to ocpus/memory.
  flex_shape_by_size = {
    small  = { ocpus = 2, memory = 8 }
    medium = { ocpus = 4, memory = 16 }
    large  = { ocpus = 8, memory = 32 }
  }
  flex_shape = local.flex_shape_by_size[local.size_class]
}

terraform {
  source = "${get_repo_root()}/infra-modules/oci/oke"
}

inputs = {
  region = local.region

  use_spot = local.env_vars.locals.use_spot

  cluster_type = "basic"
  cni_type     = "flannel"

  control_plane_is_public = true
  create_nat_gateway      = false
  create_bastion          = false
  create_operator         = false

  worker_pools = {
    e2e-pool = {
      shape            = "VM.Standard.A1.Flex"
      ocpus            = local.flex_shape.ocpus
      memory           = local.flex_shape.memory
      size             = local.env_vars.locals.node_count
      boot_volume_size = 50
    }
  }
}
