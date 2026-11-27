output "red" {
  description = "VPC spoke"
  value = {
    nombre    = google_compute_network.spoke.name
    id        = google_compute_network.spoke.id
    self_link = google_compute_network.spoke.self_link
  }
}

output "subredes" {
  description = "Subredes de la spoke (nombre => id, self_link, region, cidr, rangos_secundarios)"
  value = {
    for nombre, s in google_compute_subnetwork.subred : nombre => {
      id                 = s.id
      self_link          = s.self_link
      region             = s.region
      cidr               = s.ip_cidr_range
      rangos_secundarios = var.subredes[nombre].rangos_secundarios
    }
  }
}

output "rango_psa" {
  description = "Rango de Private Service Access"
  value = {
    nombre = google_compute_global_address.psa.name
    cidr   = var.rango_psa
  }
}

output "ip_psc_apis" {
  description = "IP del endpoint PSC hacia las APIs de Google"
  value       = google_compute_global_address.psc_apis.address
}
