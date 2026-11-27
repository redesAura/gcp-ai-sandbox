output "plantilla_model_armor" {
  description = "ID de la plantilla de Model Armor (projects/<p>/locations/<región>/templates/<id>)"
  value       = google_model_armor_template.plantilla.id
}

output "piso_model_armor" {
  description = "ID del piso de Model Armor de la carpeta"
  value       = google_model_armor_floorsetting.piso.id
}

output "dataset_registro" {
  description = "ID del dataset de registro de peticiones y respuestas"
  value       = google_bigquery_dataset.registro.dataset_id
}

output "tabla_registro" {
  description = "Destino del registro para los endpoints: bq://<proyecto>.<dataset>.<tabla>"
  value       = "bq://${var.proyecto}.${google_bigquery_dataset.registro.dataset_id}.${google_bigquery_table.registro.table_id}"
}
