output "bucket" {
  description = "Nombre del bucket de staging de los trabajos"
  value       = google_storage_bucket.staging.name
}

output "tensorboard" {
  description = "ID de la instancia de TensorBoard"
  value       = google_vertex_ai_tensorboard.tensorboard.id
}

output "metadata_store" {
  description = "ID del metadata store de Vertex ML Metadata"
  value       = google_vertex_ai_metadata_store.default.id
}

output "cuenta_servicio" {
  description = "Correo de la cuenta de servicio de los trabajos de entrenamiento"
  value       = google_service_account.entrenamiento.email
}
