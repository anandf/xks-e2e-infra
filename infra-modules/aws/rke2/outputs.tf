locals {
  ssh = "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i ${pathexpand(var.ssh_private_key_path)} ${var.ssh_user}@${module.rke2.server_public_ip}"
}

output "cluster_name" {
  description = "Name of the RKE2 cluster."
  value       = var.cluster_name
}

output "cluster_endpoint" {
  description = "RKE2 API server endpoint."
  value       = "https://${module.rke2.server_public_ip}:6443"
}

output "region" {
  description = "AWS region the cluster was created in."
  value       = var.region
}

output "server_public_ip" {
  description = "Public IP of the RKE2 server node."
  value       = module.rke2.server_public_ip
}

output "vpc_id" {
  description = "ID of the VPC the upstream module created for this run."
  value       = module.rke2.project_vpc.id
}

output "join_url" {
  description = "Supervisor URL (port 9345) an agent node would register against."
  value       = module.rke2.join_url
}

output "join_token" {
  description = "Shared token an agent node would register with."
  value       = module.rke2.join_token
  sensitive   = true
}

output "kubeconfig" {
  description = "Kubeconfig with the server's public IP, as retrieved by the upstream module. Grants cluster-admin."
  value       = module.rke2.server_kubeconfig
  sensitive   = true
}

output "kubeconfig_cmd" {
  description = <<-DESC
    Shell command that writes a kubeconfig for this cluster to $KUBECONFIG.
    Fetched over SSH rather than from the module's own kubeconfig output, so
    the command stays self-contained and matches the k3s module.
  DESC
  value       = "for i in $(seq 1 60); do ${local.ssh} 'sudo test -f /etc/rancher/rke2/rke2.yaml' 2>/dev/null && break; sleep 5; done; ${local.ssh} 'sudo cat /etc/rancher/rke2/rke2.yaml' | sed 's#https://127.0.0.1:6443#https://${module.rke2.server_public_ip}:6443#' > $KUBECONFIG"
}
