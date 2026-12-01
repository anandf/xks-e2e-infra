# Environment-wide settings for stage.
# Read by infra-live/root.hcl and by every file in infra-live/_envcommon/.

locals {
  environment = "stage"

  # On-demand everywhere: stage gates releases, so a spot reclaim must not
  # flake a run. Every platform that can do spot is pinned to Regular here.
  use_spot = false

  # T-shirt size. Each _envcommon/<platform>.hcl maps this to a concrete
  # machine type for its own cloud.
  node_size_class = "large"

  # Fixed-size pools: AKS, GKE, OKE, DOKS, Civo
  node_count = 3

  # Autoscaled pools: EKS
  min_size     = 2
  max_size     = 4
  desired_size = 3
}
