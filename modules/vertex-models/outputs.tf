output "valores_permitidos" {
  description = "Modelos y acciones que la política deja usar, en formato publishers/<editor>/models/<modelo>:<acción>"
  value       = local.valores_permitidos
}

output "politica" {
  description = "Nombre de la política de organización vertexai.allowedModels"
  value       = google_org_policy_policy.modelos_permitidos.name
}
