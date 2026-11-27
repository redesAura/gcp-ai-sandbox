output "buckets" {
  description = "Nombre del bucket por zona: { raw, curated }"
  value       = { for zona, b in google_storage_bucket.zona : zona => b.name }
}

output "datasets" {
  description = "ID del dataset de BigQuery por zona: { curated }; raw no tiene dataset"
  value       = { for zona, d in google_bigquery_dataset.zona : zona => d.dataset_id }
}
