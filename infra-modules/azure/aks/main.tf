resource "azurerm_resource_group" "e2e" {
  name     = "rg-${var.cluster_name}"
  location = var.location
  tags     = var.tags
}

resource "azurerm_kubernetes_cluster" "e2e" {
  name                = var.cluster_name
  location            = azurerm_resource_group.e2e.location
  resource_group_name = azurerm_resource_group.e2e.name
  dns_prefix          = replace(var.cluster_name, "-", "")
  sku_tier            = var.sku_tier
  tags                = var.tags

  # Azure rejects a Spot default pool outright: the default pool is the System
  # pool and must be Regular priority. Spot is only allowed on extra User
  # pools, which is what azurerm_kubernetes_cluster_node_pool.spot below is.
  default_node_pool {
    name       = var.node_pool_name
    node_count = var.system_node_count
    vm_size    = var.vm_size
  }

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_kubernetes_cluster_node_pool" "spot" {
  count = var.spot_node_count > 0 ? 1 : 0

  name                  = "spot"
  kubernetes_cluster_id = azurerm_kubernetes_cluster.e2e.id
  vm_size               = var.vm_size
  node_count            = var.spot_node_count
  mode                  = "User"
  priority              = "Spot"
  eviction_policy       = "Delete"
  spot_max_price        = var.spot_max_price

  # AKS applies this taint and label to Spot pools itself. Declaring them
  # keeps the next plan from showing drift - and makes it visible that a pod
  # without the matching toleration will not schedule here.
  node_taints = ["kubernetes.azure.com/scalesetpriority=spot:NoSchedule"]
  node_labels = {
    "kubernetes.azure.com/scalesetpriority" = "spot"
  }

  tags = var.tags
}
