output "topico" {
  description = "ID del tópico al que publican los presupuestos de los sandboxes y la alerta de GPU ociosa"
  value       = google_pubsub_topic.avisos.id
}

output "funcion" {
  description = "ID de la función de apagado"
  value       = google_cloudfunctions2_function.apagado.id
}

output "cuenta_funcion" {
  description = "Correo de la cuenta de servicio de la función"
  value       = google_service_account.funcion.email
}

output "roles_carpeta" {
  description = "Roles que la etapa debe dar a cuenta_funcion en la carpeta ai-sandbox para poder apagar recursos"
  value       = local.roles_carpeta
}
