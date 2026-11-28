output "indice" {
  description = "ID del índice"
  value       = google_vertex_ai_index.indice.id
}

output "endpoint" {
  description = "ID del index endpoint"
  value       = google_vertex_ai_index_endpoint.endpoint.id
}

output "indice_desplegado" {
  description = "ID del índice desplegado en el endpoint (deployed_index_id)"
  value       = google_vertex_ai_index_endpoint_deployed_index.desplegado.deployed_index_id
}

output "ip_psc" {
  description = "IP interna por la que se consulta el índice"
  value       = google_compute_address.psc.address
}
