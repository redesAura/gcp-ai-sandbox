output "gateway" {
  description = "ID del gateway HA VPN"
  value       = google_compute_ha_vpn_gateway.gateway.id
}

output "tuneles" {
  description = "self_link de los túneles"
  value       = google_compute_vpn_tunnel.tunel[*].self_link
}

output "router" {
  description = "Nombre del Cloud Router de la VPN"
  value       = google_compute_router.vpn.name
}
