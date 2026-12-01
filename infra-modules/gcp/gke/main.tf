# GKE historically refused to create a cluster with no node pool, so the
# standard pattern is to create a one-node default pool and delete it in the
# same apply. That transient pool runs as the Compute Engine default service
# account, which is why cluster creation needs
# roles/iam.serviceAccountUser on PROJECT_NUMBER-compute@developer...
# even when every managed pool uses a different SA.
#
# GKE 1.36.4-gke.1469000+ can create a pool-less cluster, which skips that
# requirement: set create_default_node_pool = false. remove_default_node_pool
# is deprecated upstream in favour of exactly that.
resource "google_container_cluster" "e2e" {
  name     = var.cluster_name
  location = var.zone

  remove_default_node_pool = var.create_default_node_pool ? true : null
  initial_node_count       = var.create_default_node_pool ? 1 : null

  deletion_protection = var.deletion_protection
}

resource "google_container_node_pool" "e2e" {
  name       = var.node_pool_name
  location   = var.zone
  cluster    = google_container_cluster.e2e.name
  node_count = var.node_count

  node_config {
    spot         = var.use_spot
    machine_type = var.machine_type
    oauth_scopes = var.oauth_scopes
    labels       = var.labels

    # null falls back to the Compute Engine default SA.
    service_account = var.node_service_account != "" ? var.node_service_account : null
  }
}
