output "cluster_name" {
  description = "Name of the k3d cluster."
  value       = k3d_cluster.cluster.name
}

output "cluster_endpoint" {
  description = "k3d API server endpoint on the host."
  value       = "https://${var.api_host_ip}:${var.api_port}"
}

output "network" {
  description = "Container network the cluster joined."
  value       = k3d_cluster.cluster.network
}

output "kubeconfig_cmd" {
  description = "Shell command that writes a kubeconfig for this cluster to $KUBECONFIG."
  value       = "k3d kubeconfig get ${k3d_cluster.cluster.name} > $KUBECONFIG"
}

output "kubeconfig" {
  description = "Raw kubeconfig from the provider's credentials attribute. Grants cluster-admin."
  value       = try(k3d_cluster.cluster.credentials[0].raw, null)
  sensitive   = true
}
