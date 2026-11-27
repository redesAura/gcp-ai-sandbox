output "id" {
  description = "ID de la instancia de Workbench"
  value       = google_workbench_instance.instancia.id
}

output "nombre" {
  description = "Nombre de la instancia de Workbench"
  value       = google_workbench_instance.instancia.name
}
