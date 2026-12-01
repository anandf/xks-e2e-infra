include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "envcommon" {
  path = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/rke2.hcl"
}

# Backend, provider and cluster_name come from root.hcl.
# Sizing and region come from _envcommon/rke2.hcl + ../env.hcl.
#
# Put stage-only rke2 overrides here, e.g.:
# inputs = {
#   rke2_version = "v1.32.1+rke2r1"
# }
