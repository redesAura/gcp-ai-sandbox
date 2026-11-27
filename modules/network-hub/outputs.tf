output "red" {
  description = "VPC hub"
  value = {
    nombre    = google_compute_network.hub.name
    id        = google_compute_network.hub.id
    self_link = google_compute_network.hub.self_link
  }
}

output "subredes" {
  description = "Subredes del hub (nombre => id, self_link, region, cidr, rangos_secundarios)"
  value = {
    for nombre, s in google_compute_subnetwork.subred : nombre => {
      id                 = s.id
      self_link          = s.self_link
      region             = s.region
      cidr               = s.ip_cidr_range
      rangos_secundarios = {}
    }
  }
}

output "hub_ncc" {
  description = "ID del hub de Network Connectivity Center"
  value       = google_network_connectivity_hub.hub.id
}

output "zonas_dns" {
  description = "Zonas DNS privadas (llave => nombre de la zona)"
  value = merge(
    { for k, z in google_dns_managed_zone.google : k => z.name },
    { for z in google_dns_managed_zone.onprem : "onprem" => z.name },
    { for z in google_dns_managed_zone.onprem_peering : "onprem-peering" => z.name },
  )
}
