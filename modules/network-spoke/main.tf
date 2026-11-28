locals {
  rangos_iap           = ["35.235.240.0/20"]
  rangos_health_checks = ["35.191.0.0/16", "130.211.0.0/22"]
}

# Conserva la ruta por defecto: Cloud NAT la necesita para salir a Internet
resource "google_compute_network" "spoke" {
  project                 = var.proyecto
  name                    = "${var.prefijo}-vpc-spoke"
  description             = "VPC spoke: cargas de IA de la plataforma y de los sandboxes"
  auto_create_subnetworks = false
  routing_mode            = "GLOBAL"
}

resource "google_compute_subnetwork" "subred" {
  for_each = var.subredes

  project                  = var.proyecto
  name                     = each.key
  network                  = google_compute_network.spoke.id
  region                   = each.value.region
  ip_cidr_range            = each.value.cidr
  private_ip_google_access = true

  dynamic "secondary_ip_range" {
    for_each = each.value.rangos_secundarios
    content {
      range_name    = secondary_ip_range.key
      ip_cidr_range = secondary_ip_range.value
    }
  }

  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_global_address" "psa" {
  project       = var.proyecto
  name          = "${var.prefijo}-psa"
  description   = "Rango de Private Service Access"
  network       = google_compute_network.spoke.id
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  address       = split("/", var.rango_psa)[0]
  prefix_length = tonumber(split("/", var.rango_psa)[1])
  labels        = var.etiquetas
}

resource "google_service_networking_connection" "psa" {
  network                 = google_compute_network.spoke.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.psa.name]
  deletion_policy         = "ABANDON"
}

resource "google_compute_global_address" "psc_apis" {
  project      = var.proyecto
  name         = "${var.prefijo}-psc-apis"
  description  = "Endpoint Private Service Connect hacia las APIs de Google"
  network      = google_compute_network.spoke.id
  purpose      = "PRIVATE_SERVICE_CONNECT"
  address_type = "INTERNAL"
  address      = var.ip_psc_apis
  labels       = var.etiquetas
}

# vpc-sc solo expone las APIs que soportan VPC Service Controls.
# El nombre admite como máximo 20 letras minúsculas o dígitos.
resource "google_compute_global_forwarding_rule" "psc_apis" {
  project               = var.proyecto
  name                  = "pscapis"
  network               = google_compute_network.spoke.id
  ip_address            = google_compute_global_address.psc_apis.id
  target                = "vpc-sc"
  load_balancing_scheme = ""
}

resource "google_compute_router" "nat" {
  for_each = toset(var.regiones_nat)

  project = var.proyecto
  name    = "${var.prefijo}-cr-nat-${each.key}"
  network = google_compute_network.spoke.id
  region  = each.key
}

# Todas las subredes de la región, incluidas las que 5-sandboxes crea después
resource "google_compute_router_nat" "nat" {
  for_each = toset(var.regiones_nat)

  project                            = var.proyecto
  name                               = "${var.prefijo}-nat-${each.key}"
  router                             = google_compute_router.nat[each.key].name
  region                             = each.key
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ALL"
  }
}

resource "google_network_connectivity_spoke" "spoke" {
  project     = var.proyecto
  name        = "${var.prefijo}-spoke-vpc-spoke"
  location    = "global"
  hub         = var.hub_ncc
  description = "VPC spoke como spoke de NCC"
  labels      = var.etiquetas

  linked_vpc_network {
    uri = google_compute_network.spoke.self_link
  }
}

resource "google_dns_policy" "registro" {
  project        = var.proyecto
  name           = "${var.prefijo}-vpc-spoke-registro"
  description    = "Registra las consultas DNS de la VPC spoke"
  enable_logging = true

  networks {
    network_url = google_compute_network.spoke.self_link
  }
}

# Las reglas deny van antes que allow-interno. 5-sandboxes agrega, con prioridad
# menor a 900, el allow del /22 de cada equipo hacia sí mismo.
resource "google_compute_firewall" "deny_entre_sandboxes" {
  count = length(var.rangos_sandboxes) > 0 ? 1 : 0

  project            = var.proyecto
  name               = "${var.prefijo}-vpc-spoke-deny-entre-sandboxes"
  network            = google_compute_network.spoke.id
  direction          = "INGRESS"
  priority           = 900
  source_ranges      = var.rangos_sandboxes
  destination_ranges = var.rangos_sandboxes

  deny {
    protocol = "all"
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_firewall" "deny_sandbox_a_datos" {
  count = length(var.rangos_sandboxes) > 0 && length(var.subredes_sin_acceso_sandbox) > 0 ? 1 : 0

  project            = var.proyecto
  name               = "${var.prefijo}-vpc-spoke-deny-sandbox-a-datos"
  network            = google_compute_network.spoke.id
  direction          = "INGRESS"
  priority           = 910
  source_ranges      = var.rangos_sandboxes
  destination_ranges = flatten([for n in var.subredes_sin_acceso_sandbox : concat([var.subredes[n].cidr], values(var.subredes[n].rangos_secundarios))])

  deny {
    protocol = "all"
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_firewall" "interno" {
  project       = var.proyecto
  name          = "${var.prefijo}-vpc-spoke-allow-interno"
  network       = google_compute_network.spoke.id
  direction     = "INGRESS"
  priority      = 1000
  source_ranges = var.rangos_internos

  allow {
    protocol = "all"
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_firewall" "iap" {
  project       = var.proyecto
  name          = "${var.prefijo}-vpc-spoke-allow-iap"
  network       = google_compute_network.spoke.id
  direction     = "INGRESS"
  priority      = 1010
  source_ranges = local.rangos_iap

  allow {
    protocol = "tcp"
    ports    = ["22", "3389"]
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_firewall" "health_checks" {
  project       = var.proyecto
  name          = "${var.prefijo}-vpc-spoke-allow-health-checks"
  network       = google_compute_network.spoke.id
  direction     = "INGRESS"
  priority      = 1020
  source_ranges = local.rangos_health_checks

  allow {
    protocol = "tcp"
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}
