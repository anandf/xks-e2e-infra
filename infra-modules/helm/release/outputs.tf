output "release_name" {
  description = "Name of the installed Helm release."
  value       = helm_release.this.name
}

output "namespace" {
  description = "Namespace the release was installed into."
  value       = helm_release.this.namespace
}

output "cluster_name" {
  description = "Cluster this release was installed onto."
  value       = var.cluster_name
}

output "chart_ref" {
  description = "Fully qualified OCI reference that was installed."
  value       = "${var.chart_repository}/${var.chart_name}:${var.chart_version}"
}

output "kubeconfig_path" {
  description = "Kubeconfig the release was installed through."
  value       = var.kubeconfig_path
}

output "status" {
  description = "Release status reported by Helm."
  value       = try(helm_release.this.status, null)
}

output "revision" {
  description = "Release revision. Shape of the metadata attribute differs between helm provider v2 and v3, so both are tried."
  value       = try(helm_release.this.metadata[0].revision, helm_release.this.metadata.revision, null)
}
