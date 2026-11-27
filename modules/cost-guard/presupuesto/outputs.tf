output "id" {
  description = "ID del presupuesto"
  value       = google_billing_budget.sandbox.id
}

output "nombre_visible" {
  description = "Nombre visible del presupuesto, que termina con el ID del proyecto"
  value       = google_billing_budget.sandbox.display_name
}
