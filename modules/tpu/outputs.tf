output "id" {
  description = "ID de la VM de TPU"
  value       = google_tpu_v2_vm.tpu.id
}

output "nombre" {
  description = "Nombre de la VM de TPU"
  value       = google_tpu_v2_vm.tpu.name
}
