output "proyecto_host" {
  description = "ID del proyecto net-hub, host de la Shared VPC"
  value       = google_compute_shared_vpc_host_project.host.project
}

output "red_hub" {
  description = "VPC hub: { nombre, id, self_link }"
  value       = module.hub.red
}

output "red_spoke" {
  description = "VPC spoke: { nombre, id, self_link }"
  value       = module.spoke.red
}

output "subredes" {
  description = "Subredes de las dos VPC: nombre => { id, self_link, region, cidr, rangos_secundarios }"
  value       = merge(module.hub.subredes, module.spoke.subredes)
}

output "rango_psa" {
  description = "Private Service Access de la VPC spoke: { nombre, cidr }"
  value       = module.spoke.rango_psa
}

output "rangos_control_plane_gke" {
  description = "Rango /28 reservado por región para el control plane privado de GKE (4-ai-platform)"
  value       = local.rangos_control_plane_gke
}

output "bloque_sandboxes" {
  description = "Bloque por región del que 5-sandboxes saca un /22 por equipo según subnet_index"
  value       = local.bloque_sandboxes
}

output "ip_psc_apis" {
  description = "IP del endpoint PSC hacia las APIs de Google"
  value       = module.spoke.ip_psc_apis
}
