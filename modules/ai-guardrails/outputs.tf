output "plantilla_model_armor" {
  description = "ID de la plantilla de Model Armor (projects/<p>/locations/<región>/templates/<id>)"
  value       = google_model_armor_template.plantilla.id
}

output "piso_model_armor" {
  description = "ID del piso de Model Armor de la carpeta"
  value       = module.piso.id
}

output "dataset_registro" {
  description = "ID del dataset de registro de peticiones y respuestas"
  value       = google_bigquery_dataset.registro.dataset_id
}

output "prefijo_tabla_registro" {
  description = "bq://<proyecto>.<dataset> del registro; cada endpoint le agrega .<tabla> con un nombre propio que todavía no exista"
  value       = "bq://${var.proyecto}.${google_bigquery_dataset.registro.dataset_id}"
}

output "pisos_proyecto" {
  description = "Proyecto => ID de su piso de Model Armor conectado a Vertex AI"
  value       = { for p, m in module.piso_proyecto : p => m.id }
}
