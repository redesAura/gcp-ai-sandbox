output "plantillas" {
  description = "IDs de las plantillas: { inspeccion, anonimizacion }"
  value = {
    inspeccion    = google_data_loss_prevention_inspect_template.datos_personales.id
    anonimizacion = google_data_loss_prevention_deidentify_template.reemplazo.id
  }
}

output "disparadores" {
  description = "IDs de los job triggers: { anonimizar, verificar }"
  value = {
    anonimizar = google_data_loss_prevention_job_trigger.anonimizar_raw.id
    verificar  = google_data_loss_prevention_job_trigger.verificar_curated.id
  }
}

output "dataset_hallazgos" {
  description = "ID del dataset de BigQuery con los hallazgos"
  value       = google_bigquery_dataset.hallazgos.dataset_id
}

output "agente_dlp" {
  description = "Correo del agente de servicio de Sensitive Data Protection; va a cuentas_dlp de data-lake con el prefijo serviceAccount:"
  value       = local.agente_dlp
}
