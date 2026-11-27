output "tablero" {
  description = "ID del tablero de GPU, Vertex AI y tokens"
  value       = google_monitoring_dashboard.plataforma.id
}

output "alerta_gpu_ociosa" {
  description = "ID de la política de alerta de GPU ociosa"
  value       = google_monitoring_alert_policy.gpu_ociosa.name
}

output "slo" {
  description = "ID del SLO de disponibilidad de la plataforma"
  value       = google_monitoring_slo.disponibilidad.id
}

output "vista_costos" {
  description = "ID de la vista de costos por equipo, servicio y acelerador; null si crear_vista_costos es false"
  value       = one(google_bigquery_table.costos[*].id)
}
