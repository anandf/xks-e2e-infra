output "cluster_name" {
  description = "Name of the provisioned DOKS cluster."
  value       = digitalocean_kubernetes_cluster.e2e.name
}

output "cluster_id" {
  description = "ID of the provisioned DOKS cluster."
  value       = digitalocean_kubernetes_cluster.e2e.id
}

output "cluster_endpoint" {
  description = "DOKS API server endpoint."
  value       = digitalocean_kubernetes_cluster.e2e.endpoint
}

output "kubernetes_version" {
  description = "Kubernetes version the cluster was created with."
  value       = digitalocean_kubernetes_cluster.e2e.version
}

output "region" {
  description = "DigitalOcean region the cluster was created in."
  value       = digitalocean_kubernetes_cluster.e2e.region
}

output "kubeconfig_cmd" {
  description = "Shell command that writes a kubeconfig for this cluster to $KUBECONFIG."
  value       = "doctl kubernetes cluster kubeconfig show ${digitalocean_kubernetes_cluster.e2e.name} > $KUBECONFIG"
}
