locals {
  ssh = "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i ${pathexpand(var.ssh_private_key_path)} ubuntu@${aws_instance.server.public_ip}"
}

output "cluster_name" {
  description = "Name of the k3s cluster."
  value       = var.cluster_name
}

output "cluster_endpoint" {
  description = "k3s API server endpoint."
  value       = "https://${aws_instance.server.public_ip}:6443"
}

output "region" {
  description = "AWS region the cluster was created in."
  value       = var.region
}

output "vpc_id" {
  description = "ID of the throwaway VPC created for this run."
  value       = module.vpc.vpc_id
}

output "server_public_ip" {
  description = "Public IP of the k3s server node."
  value       = aws_instance.server.public_ip
}

output "agent_public_ips" {
  description = "Public IPs of the k3s agent nodes."
  value       = aws_instance.agent[*].public_ip
}

output "kubeconfig_cmd" {
  description = <<-DESC
    Shell command that writes a kubeconfig for this cluster to $KUBECONFIG.
    Unlike the managed modules this goes over SSH, and polls because apply
    returns as soon as the instance is running - k3s is still installing.
  DESC
  value       = "for i in $(seq 1 60); do ${local.ssh} 'sudo test -f /etc/rancher/k3s/k3s.yaml' 2>/dev/null && break; sleep 5; done; ${local.ssh} 'sudo cat /etc/rancher/k3s/k3s.yaml' | sed 's#https://127.0.0.1:6443#https://${aws_instance.server.public_ip}:6443#' > $KUBECONFIG"
}
