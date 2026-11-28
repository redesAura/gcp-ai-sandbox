output "id" {
  description = "ID completo del endpoint"
  value       = google_vertex_ai_endpoint.endpoint.id
}

output "nombre" {
  description = "ID numérico del endpoint, el que piden gcloud y el SDK"
  value       = google_vertex_ai_endpoint.endpoint.name
}

output "ip_psc" {
  description = "IP interna del endpoint de Private Service Connect, o null si todavía no se creó"
  value       = local.con_consumidor ? google_compute_address.psc[0].address : null
}
