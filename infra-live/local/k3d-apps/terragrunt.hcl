include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "envcommon" {
  path = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/helm.hcl"
}


# Installs the OCI Helm chart onto the cluster built by ../k3d.
#
# Put local-only k3d chart overrides here, e.g.:
# inputs = {
#   chart_version = "2.1.0"
# }
