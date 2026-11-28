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

output "cuotas_gpu" {
  description = "Familia/tipo (demanda o spot) => nombre de la preferencia de cuota de GPU; todas/demanda es la cuota global GPUS-ALL-REGIONS"
  value = merge(
    { for k, c in google_cloud_quotas_quota_preference.gpu : k => c.name },
    { for c in google_cloud_quotas_quota_preference.gpu_global : "todas/demanda" => c.name },
  )
}
