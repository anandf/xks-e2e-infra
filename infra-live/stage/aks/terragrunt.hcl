include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "envcommon" {
  path = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/aks.hcl"
}

# Backend, provider and cluster_name come from root.hcl.
# Sizing, region and spot policy come from _envcommon/aks.hcl + ../env.hcl.
#
# Put stage-only aks overrides here, e.g.:
# inputs = {
#   node_count = 2
# }
