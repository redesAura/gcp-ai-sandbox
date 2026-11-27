locals {
  rangos_iap           = ["35.235.240.0/20"]
  rangos_health_checks = ["35.191.0.0/16", "130.211.0.0/22"]
  vip_restricted       = "199.36.153.4/30"
}

resource "google_compute_network" "hub" {
  project                 = var.proyecto
  name                    = "${var.prefijo}-vpc-hub"
  description             = "VPC hub: conectividad on-premises y DNS"
  auto_create_subnetworks = false
  routing_mode            = "GLOBAL"
  # Sin ruta 0.0.0.0/0: el hub no tiene cargas que salgan a Internet
  delete_default_routes_on_create = true
}

resource "google_compute_subnetwork" "subred" {
  for_each = var.subredes

  project                  = var.proyecto
  name                     = each.key
  network                  = google_compute_network.hub.id
  region                   = each.value.region
  ip_cidr_range            = each.value.cidr
  private_ip_google_access = true

  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# On-premises llega a las APIs por restricted.googleapis.com a través de la VPN
resource "google_compute_route" "vip_restricted" {
  project          = var.proyecto
  name             = "${var.prefijo}-vpc-hub-restricted-apis"
  network          = google_compute_network.hub.id
  dest_range       = local.vip_restricted
  next_hop_gateway = "default-internet-gateway"
  priority         = 1000
}

resource "google_network_connectivity_hub" "hub" {
  project         = var.proyecto
  name            = "${var.prefijo}-ncc"
  description     = "Hub de NCC que une la VPC hub, la VPC spoke y la VPN"
  preset_topology = "MESH"
  labels          = var.etiquetas
}

resource "google_network_connectivity_spoke" "hub" {
  project     = var.proyecto
  name        = "${var.prefijo}-spoke-vpc-hub"
  location    = "global"
  hub         = google_network_connectivity_hub.hub.id
  description = "VPC hub como spoke de NCC"
  labels      = var.etiquetas

  linked_vpc_network {
    uri = google_compute_network.hub.self_link
  }
}

resource "google_compute_firewall" "interno" {
  project       = var.proyecto
  name          = "${var.prefijo}-vpc-hub-allow-interno"
  network       = google_compute_network.hub.id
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
  name          = "${var.prefijo}-vpc-hub-allow-iap"
  network       = google_compute_network.hub.id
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
  name          = "${var.prefijo}-vpc-hub-allow-health-checks"
  network       = google_compute_network.hub.id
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
