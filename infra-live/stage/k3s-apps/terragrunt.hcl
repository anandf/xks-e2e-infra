include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "envcommon" {
  path = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/helm.hcl"
}

# Installs the OCI Helm chart onto the cluster built by ../k3s.
# The kubeconfig path is derived from E2E_RUN_ID + "stage" + "k3s" and
# fetched from that unit's kubeconfig_cmd output before plan/apply.
#
# Put stage-only k3s chart overrides here, e.g.:
# inputs = {
#   chart_version = "2.1.0"
#   set_values = [
#     { name = "controller.replicaCount", value = "2" },
#   ]
# }
