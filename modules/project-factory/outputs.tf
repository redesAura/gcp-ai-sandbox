output "project_id" {
  description = "ID del proyecto"
  value       = google_project.proyecto.project_id
}

output "numero" {
  description = "Número del proyecto"
  value       = google_project.proyecto.number
}

output "agentes" {
  description = "Servicio => correo de su agente de servicio, para los servicios de identidades y para storage y bigquery si sus APIs están activas"
  value = merge(
    { for s, a in google_project_service_identity.agente : s => a.email },
    local.con_storage ? { "storage.googleapis.com" = data.google_storage_project_service_account.agente[0].email_address } : {},
    local.con_bigquery ? { "bigquery.googleapis.com" = data.google_bigquery_default_service_account.agente[0].email } : {},
  )
}
