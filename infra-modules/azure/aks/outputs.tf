output "cluster_name" {
  description = "Name of the provisioned AKS cluster."
  value       = azurerm_kubernetes_cluster.e2e.name
}

output "cluster_id" {
  description = "Fully qualified Azure resource ID of the AKS cluster."
  value       = azurerm_kubernetes_cluster.e2e.id
}

output "resource_group_name" {
  description = "Resource group holding the AKS cluster."
  value       = azurerm_resource_group.e2e.name
}

output "region" {
  description = "Azure region the cluster was created in."
  value       = azurerm_resource_group.e2e.location
}

output "spot_node_pool_name" {
  description = "Name of the Spot user pool, or null when none was created."
  value       = try(azurerm_kubernetes_cluster_node_pool.spot[0].name, null)
}

output "kubeconfig_cmd" {
  description = "Shell command that writes a kubeconfig for this cluster to $KUBECONFIG."
  value       = "az aks get-credentials --resource-group ${azurerm_resource_group.e2e.name} --name ${azurerm_kubernetes_cluster.e2e.name} --file $KUBECONFIG --overwrite-existing"
}
