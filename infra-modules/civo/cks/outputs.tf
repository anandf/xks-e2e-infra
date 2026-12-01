output "cluster_name" {
  description = "Name of the provisioned Civo cluster."
  value       = civo_kubernetes_cluster.e2e.name
}

output "cluster_id" {
  description = "ID of the provisioned Civo cluster."
  value       = civo_kubernetes_cluster.e2e.id
}

output "cluster_endpoint" {
  description = "Civo Kubernetes API server endpoint."
  value       = civo_kubernetes_cluster.e2e.api_endpoint
}

output "network_id" {
  description = "ID of the network created for this run."
  value       = civo_network.e2e.id
}

output "region" {
  description = "Civo region the cluster was created in."
  value       = var.region
}

output "kubeconfig_cmd" {
  description = "Shell command that writes a kubeconfig for this cluster to $KUBECONFIG."
  value       = "civo kubernetes config ${civo_kubernetes_cluster.e2e.name} --region ${var.region} > $KUBECONFIG"
}
