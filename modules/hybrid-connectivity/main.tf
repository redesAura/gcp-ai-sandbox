# La PSK queda en el estado (cifrado en el bucket de 0-bootstrap); Terraform 1.9 no tiene recursos efímeros
data "google_secret_manager_secret_version" "psk" {
  secret = var.secreto_psk
}

resource "google_compute_ha_vpn_gateway" "gateway" {
  project = var.proyecto
  name    = "${var.prefijo}-vpn-onprem-${var.region}"
  network = var.red
  region  = var.region
  labels  = var.etiquetas
}

resource "google_compute_external_vpn_gateway" "onprem" {
  project         = var.proyecto
  name            = "${var.prefijo}-peer-onprem"
  description     = "Gateway VPN on-premises"
  redundancy_type = "TWO_IPS_REDUNDANCY"
  labels          = var.etiquetas

  dynamic "interface" {
    for_each = var.ips_peer
    content {
      id         = interface.key
      ip_address = interface.value
    }
  }
}

resource "google_compute_router" "vpn" {
  project = var.proyecto
  name    = "${var.prefijo}-cr-vpn-${var.region}"
  network = var.red
  region  = var.region

  bgp {
    asn               = var.asn_router
    advertise_mode    = "CUSTOM"
    advertised_groups = ["ALL_SUBNETS"]

    dynamic "advertised_ip_ranges" {
      for_each = var.rangos_anunciados
      content {
        range       = advertised_ip_ranges.key
        description = advertised_ip_ranges.value
      }
    }
  }
}

# Túnel i: interfaz i del gateway de Google con la IP i del peer
resource "google_compute_vpn_tunnel" "tunel" {
  count = length(var.sesiones_bgp)

  project                         = var.proyecto
  name                            = "${var.prefijo}-vpn-onprem-${var.region}-${count.index}"
  region                          = var.region
  vpn_gateway                     = google_compute_ha_vpn_gateway.gateway.id
  vpn_gateway_interface           = count.index
  peer_external_gateway           = google_compute_external_vpn_gateway.onprem.id
  peer_external_gateway_interface = count.index
  router                          = google_compute_router.vpn.id
  ike_version                     = 2
  shared_secret                   = chomp(data.google_secret_manager_secret_version.psk.secret_data)
  labels                          = var.etiquetas
}

resource "google_compute_router_interface" "tunel" {
  count = length(var.sesiones_bgp)

  project    = var.proyecto
  name       = "${var.prefijo}-if-onprem-${count.index}"
  router     = google_compute_router.vpn.name
  region     = var.region
  ip_range   = var.sesiones_bgp[count.index].rango_local
  vpn_tunnel = google_compute_vpn_tunnel.tunel[count.index].name
}

resource "google_compute_router_peer" "tunel" {
  count = length(var.sesiones_bgp)

  project                   = var.proyecto
  name                      = "${var.prefijo}-bgp-onprem-${count.index}"
  router                    = google_compute_router.vpn.name
  region                    = var.region
  interface                 = google_compute_router_interface.tunel[count.index].name
  peer_ip_address           = var.sesiones_bgp[count.index].ip_peer
  peer_asn                  = var.asn_peer
  advertised_route_priority = 100
}

resource "google_network_connectivity_spoke" "vpn" {
  project     = var.proyecto
  name        = "${var.prefijo}-spoke-vpn-onprem"
  location    = var.region
  hub         = var.hub_ncc
  description = "Túneles HA VPN hacia on-premises"
  labels      = var.etiquetas

  linked_vpn_tunnels {
    uris                       = google_compute_vpn_tunnel.tunel[*].self_link
    site_to_site_data_transfer = false
  }
}
