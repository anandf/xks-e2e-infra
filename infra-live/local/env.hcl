# Environment-wide settings for local (kind and k3d on Podman).
#
# Deliberately smaller than dev/test/stage: there is no region, no spot market
# and no machine type to choose, so use_spot and node_size_class are absent.
# Anything reading them would be lying about what it controls.

locals {
  environment = "local"

  # Worker nodes alongside the control plane. 1 is enough to exercise
  # scheduling and node affinity; 0 gives the fastest possible cluster.
  node_count = 1
}
