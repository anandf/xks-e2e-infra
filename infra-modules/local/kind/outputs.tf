output "cluster_name" {
  description = "Name of the kind cluster."
  value       = var.cluster_name
  depends_on  = [kind_cluster.cluster]
}

output "container_runtime" {
  description = "Runtime kind was told to drive."
  value       = var.container_runtime != "" ? var.container_runtime : "(auto-detected)"
}


output "kubeconfig_cmd" {
  description = "Shell command that writes a kubeconfig for this cluster to $KUBECONFIG."
  value       = "KIND_EXPERIMENTAL_PROVIDER=${var.container_runtime} kind get kubeconfig --name ${var.cluster_name} > $KUBECONFIG"
  depends_on  = [kind_cluster.cluster]
}

output "kubeconfig_path" {
  value = kind_cluster.cluster.kubeconfig_path
}