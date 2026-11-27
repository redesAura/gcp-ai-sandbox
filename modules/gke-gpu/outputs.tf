output "nombre" {
  description = "Nombre del clúster"
  value       = google_container_cluster.cluster.name
}

output "id" {
  description = "ID del clúster"
  value       = google_container_cluster.cluster.id
}

output "region" {
  description = "Región del clúster"
  value       = google_container_cluster.cluster.location
}

output "cuenta_nodos" {
  description = "Correo de la cuenta de servicio de los nodos"
  value       = google_service_account.nodos.email
}

output "endpoint" {
  description = "IP privada del control plane"
  value       = google_container_cluster.cluster.endpoint
  sensitive   = true
}
