include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "envcommon" {
  path = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/vke.hcl"
}

# Backend, provider and cluster_name come from root.hcl.
# Sizing, region and spot policy come from _envcommon/vke.hcl + ../env.hcl.
#
# Put stage-only vke overrides here, e.g.:
# inputs = {
#   node_count = 2
# }
