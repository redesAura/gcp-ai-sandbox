output "repositorios" {
  description = "ID del repositorio de Artifact Registry por formato (docker, kfp, python)"
  value       = { for f, r in google_artifact_registry_repository.repo : f => r.id }
}

output "urls_repositorios" {
  description = "Dirección de cada repositorio por formato, por ejemplo us-central1-docker.pkg.dev/<proyecto>/<repo>"
  value       = { for f, r in google_artifact_registry_repository.repo : f => "${var.region}-${f}.pkg.dev/${var.proyecto}/${r.repository_id}" }
}

output "bucket_pipelines" {
  description = "Nombre del bucket raíz de los pipelines"
  value       = google_storage_bucket.pipelines.name
}

output "metadata_store" {
  description = "ID del metadata store de Vertex AI"
  value       = google_vertex_ai_metadata_store.default.id
}

output "feature_store" {
  description = "ID de la tienda en línea de Feature Store, o null si no se creó"
  value       = var.feature_store ? google_vertex_ai_feature_online_store.tienda[0].id : null
}

output "adjunto_psc_feature_store" {
  description = "Service attachment al que se conecta un endpoint de Private Service Connect para leer la tienda en línea"
  value       = var.feature_store ? google_vertex_ai_feature_online_store.tienda[0].dedicated_serving_endpoint[0].service_attachment : null
}

output "cuenta_pipelines" {
  description = "Correo de la cuenta de servicio de los pipelines"
  value       = google_service_account.pipelines.email
}
