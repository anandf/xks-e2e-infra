output "cluster_name" {
  description = "Label of the provisioned LKE cluster."
  value       = linode_lke_cluster.e2e.label
}

output "cluster_id" {
  description = "Numeric ID of the provisioned LKE cluster."
  value       = linode_lke_cluster.e2e.id
}

output "cluster_endpoint" {
  description = "LKE API server endpoints."
  value       = linode_lke_cluster.e2e.api_endpoints
}

output "region" {
  description = "Linode region the cluster was created in."
  value       = linode_lke_cluster.e2e.region
}

output "kubeconfig_cmd" {
  description = "Shell command that writes a kubeconfig for this cluster to $KUBECONFIG."
  value       = "linode-cli lke kubeconfig-view ${linode_lke_cluster.e2e.id} --text --no-headers | base64 -d > $KUBECONFIG"
}

output "kubeconfig" {
  description = "Base64-encoded kubeconfig. Grants cluster-admin - handle accordingly."
  value       = linode_lke_cluster.e2e.kubeconfig
  sensitive   = true
}
