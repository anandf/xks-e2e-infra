output "cluster_name" {
  description = "Name of the provisioned GKE cluster."
  value       = google_container_cluster.e2e.name
}

output "cluster_endpoint" {
  description = "GKE API server endpoint."
  value       = google_container_cluster.e2e.endpoint
}

output "region" {
  description = "GCP region the cluster was created in."
  value       = var.region
}

output "zone" {
  description = "Zone the cluster was created in."
  value       = google_container_cluster.e2e.location
}

output "project_id" {
  description = "GCP project the cluster lives in."
  value       = var.project_id
}

locals {
  # gcloud does NOT read GOOGLE_APPLICATION_CREDENTIALS for its own account.
  # That variable is for client libraries - which is why Terraform
  # authenticates fine while gcloud reports
  #   "You do not currently have an active account selected."
  #
  # So hand gcloud the same key before calling it. Two details:
  #
  #   * CLOUDSDK_CONFIG points at a throwaway config directory, so activating
  #     the service account never touches the caller's own `gcloud auth login`
  #     or switches their active account.
  #   * When GOOGLE_APPLICATION_CREDENTIALS is unset we skip all of it and
  #     fall through to whatever account the caller already has active.
  #
  # CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE looks like it should do this but
  # does not register an account for gcloud commands.
  gcloud_activate = join(" ", [
    "if [ -n \"$GOOGLE_APPLICATION_CREDENTIALS\" ]; then",
    "export CLOUDSDK_CONFIG=\"/tmp/gcloud-e2e-${var.cluster_name}\";",
    "mkdir -p \"$CLOUDSDK_CONFIG\";",
    "gcloud auth activate-service-account --key-file=\"$GOOGLE_APPLICATION_CREDENTIALS\" --quiet >/dev/null;",
    "fi;",
  ])
}

output "kubeconfig_cmd" {
  description = <<-DESC
    Shell command that writes a kubeconfig for this cluster to $KUBECONFIG.

    Activates GOOGLE_APPLICATION_CREDENTIALS with gcloud first, in an isolated
    CLOUDSDK_CONFIG, because gcloud ignores that variable for its own account.

    Note kubectl then authenticates through gke-gcloud-auth-plugin, which uses
    Application Default Credentials - so keep GOOGLE_APPLICATION_CREDENTIALS
    exported when you use the kubeconfig, not just when you fetch it.
  DESC
  value       = "${local.gcloud_activate} gcloud container clusters get-credentials ${google_container_cluster.e2e.name} --zone ${google_container_cluster.e2e.location} --project ${var.project_id}"
}
