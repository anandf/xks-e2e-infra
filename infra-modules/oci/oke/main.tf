locals {
  # The upstream module takes preemptible settings per pool under the key
  # "preemptible_config"; enable=false is its own default, so this is a no-op
  # when var.use_spot is false.
  worker_pools = {
    for name, pool in var.worker_pools : name => merge(pool, {
      preemptible_config = {
        enable                  = var.use_spot
        is_preserve_boot_volume = var.preserve_boot_volume_on_preempt
      }
    })
  }
}

module "oke" {
  source  = "oracle-terraform-modules/oke/oci"
  version = "~> 5.5"

  compartment_id = var.compartment_ocid
  cluster_name   = var.cluster_name
  cluster_type   = var.cluster_type
  cni_type       = var.cni_type

  create_bastion     = var.create_bastion
  create_operator    = var.create_operator
  create_nat_gateway = var.create_nat_gateway

  control_plane_is_public           = var.control_plane_is_public
  assign_public_ip_to_control_plane = var.control_plane_is_public

  worker_pools = local.worker_pools
}
