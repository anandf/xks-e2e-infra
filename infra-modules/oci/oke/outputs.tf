output "cluster_name" {
  description = "Name of the provisioned OKE cluster."
  value       = var.cluster_name
}

output "cluster_id" {
  description = "OCID of the provisioned OKE cluster."
  value       = module.oke.cluster_id
}

output "region" {
  description = "OCI region the cluster was created in."
  value       = var.region
}

output "compartment_id" {
  description = "Compartment the cluster lives in."
  value       = var.compartment_ocid
}

output "kubeconfig_cmd" {
  description = "Shell command that writes a kubeconfig for this cluster to $KUBECONFIG."
  value       = "oci ce cluster create-kubeconfig --cluster-id ${module.oke.cluster_id} --file $KUBECONFIG --region ${var.region} --token-version 2.0.0 --kube-endpoint PUBLIC_ENDPOINT"
}
