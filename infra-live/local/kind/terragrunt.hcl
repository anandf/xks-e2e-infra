include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "envcommon" {
  path = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/kind.hcl"
}

# State is local, not S3 - see the comment in _envcommon/kind.hcl.
#
# Put local-only kind overrides here, e.g.:
# inputs = {
#   worker_count = 2
# }
