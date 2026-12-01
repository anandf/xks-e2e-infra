output "cluster_name" {
  description = "Label of the provisioned VKE cluster."
  value       = vultr_kubernetes.e2e.label
}

output "cluster_id" {
  description = "ID of the provisioned VKE cluster."
  value       = vultr_kubernetes.e2e.id
}

output "cluster_endpoint" {
  description = "VKE API server endpoint."
  value       = vultr_kubernetes.e2e.endpoint
}

output "region" {
  description = "Vultr region the cluster was created in."
  value       = vultr_kubernetes.e2e.region
}

output "kubeconfig_cmd" {
  description = "Shell command that writes a kubeconfig for this cluster to $KUBECONFIG."
  value       = "vultr-cli kubernetes config ${vultr_kubernetes.e2e.id} | base64 -d > $KUBECONFIG"
}

output "kubeconfig" {
  description = "Base64-encoded kubeconfig. Grants cluster-admin - handle accordingly."
  value       = vultr_kubernetes.e2e.kube_config
  sensitive   = true
}
