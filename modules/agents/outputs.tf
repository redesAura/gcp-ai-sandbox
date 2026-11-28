output "id" {
  description = "ID del servicio de Cloud Run del agente"
  value       = google_cloud_run_v2_service.agente.id
}

output "uri" {
  description = "URI interna del agente"
  value       = google_cloud_run_v2_service.agente.uri
}

output "cuenta_servicio" {
  description = "Correo de la cuenta de servicio del agente"
  value       = google_service_account.agente.email
}
