include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "envcommon" {
  path = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/k3d.hcl"
}

# State is local, not S3 - see the comment in _envcommon/k3d.hcl.
#
# Put local-only k3d overrides here, e.g.:
# inputs = {
#   agent_count = 2
#   port_mappings = [{
#     container_port = 80
#     host_port      = 8080
#     node_filters   = ["loadbalancer"]
#   }]
# }
