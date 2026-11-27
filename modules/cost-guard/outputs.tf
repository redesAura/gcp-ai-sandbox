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
