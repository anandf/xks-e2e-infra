# Environment-wide settings for test.
# Read by infra-live/root.hcl and by every file in infra-live/_envcommon/.

locals {
  environment = "test"

  # Still spot / preemptible: a reclaim here costs a rerun, not a release.
  # Honoured by EKS, GKE, OKE and the k3s agents; AKS gets a Spot user pool
  # alongside its mandatory Regular system pool. DOKS, Civo, LKE and VKE have
  # no spot tier at all, and RKE2 is a single node, so those five run on-demand.
  use_spot = true

  # T-shirt size. Each _envcommon/<platform>.hcl maps this to a concrete
  # machine type for its own cloud.
  node_size_class = "medium"

  # Fixed-size pools: AKS, GKE, OKE, DOKS, Civo
  node_count = 2

  # Autoscaled pools: EKS
  min_size     = 1
  max_size     = 3
  desired_size = 2
}
