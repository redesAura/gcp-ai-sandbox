mock_provider "google" {
  mock_data "google_secret_manager_secret_version" {
    defaults = {
      secret_data = "psk-de-prueba\n"
    }
  }
}

variables {
  proyecto    = "redesaura-net-hub"
  prefijo     = "redesaura"
  red         = "https://www.googleapis.com/compute/v1/projects/redesaura-net-hub/global/networks/redesaura-vpc-hub"
  hub_ncc     = "projects/redesaura-net-hub/locations/global/hubs/redesaura-ncc"
  ips_peer    = ["203.0.113.10", "203.0.113.11"]
  secreto_psk = "projects/redesaura-security/secrets/redesaura-vpn-psk"

  rangos_anunciados = {
    "10.10.32.0/22" = "AI platform us-central1"
    "10.10.16.0/20" = "Private Service Access"
  }

  etiquetas = {
    team        = "plataforma"
    owner       = "plataforma"
    cost_center = "ti-ia"
    expires     = "never"
    managed_by  = "terraform"
  }
}

run "dos_tuneles_ikev2_en_us_central1" {
  command = plan

  assert {
    condition     = length(google_compute_vpn_tunnel.tunel) == 2
    error_message = "HA VPN debe tener dos túneles."
  }

  assert {
    condition     = alltrue([for t in google_compute_vpn_tunnel.tunel : t.ike_version == 2 && t.region == "us-central1"])
    error_message = "Los túneles deben usar IKEv2 en us-central1."
  }

  assert {
    condition     = [for t in google_compute_vpn_tunnel.tunel : [t.vpn_gateway_interface, t.peer_external_gateway_interface]] == [[0, 0], [1, 1]]
    error_message = "Cada túnel debe usar una interfaz distinta del gateway y del peer."
  }

  assert {
    condition     = alltrue([for t in google_compute_vpn_tunnel.tunel : t.shared_secret == "psk-de-prueba"])
    error_message = "La PSK debe salir de Secret Manager, sin salto de línea."
  }
}

run "sesiones_bgp" {
  command = plan

  assert {
    condition     = google_compute_router_interface.tunel[*].ip_range == ["169.254.0.1/30", "169.254.1.1/30"]
    error_message = "Las interfaces del router deben usar 169.254.0.1/30 y 169.254.1.1/30."
  }

  assert {
    condition     = google_compute_router_peer.tunel[*].peer_ip_address == ["169.254.0.2", "169.254.1.2"]
    error_message = "Los peers BGP deben ser 169.254.0.2 y 169.254.1.2."
  }

  assert {
    condition     = alltrue([for p in google_compute_router_peer.tunel : p.peer_asn == 65001])
    error_message = "El ASN on-premises debe ser 65001."
  }

  assert {
    condition     = google_compute_router.vpn.bgp[0].asn == 64512
    error_message = "El ASN del Cloud Router debe ser 64512."
  }
}

run "anuncio_personalizado" {
  command = plan

  assert {
    condition     = google_compute_router.vpn.bgp[0].advertise_mode == "CUSTOM" && contains(google_compute_router.vpn.bgp[0].advertised_groups, "ALL_SUBNETS")
    error_message = "El router debe anunciar sus subredes y los rangos personalizados."
  }

  assert {
    condition     = toset([for r in google_compute_router.vpn.bgp[0].advertised_ip_ranges : r.range]) == toset(["10.10.32.0/22", "10.10.16.0/20"])
    error_message = "El router debe anunciar los rangos de la spoke."
  }
}

run "peer_con_dos_ips" {
  command = plan

  assert {
    condition     = google_compute_external_vpn_gateway.onprem.redundancy_type == "TWO_IPS_REDUNDANCY"
    error_message = "El gateway on-premises debe tener dos IP."
  }

  assert {
    condition     = [for i in google_compute_external_vpn_gateway.onprem.interface : i.ip_address] == ["203.0.113.10", "203.0.113.11"]
    error_message = "Las interfaces del peer deben usar las IP indicadas."
  }
}

run "spoke_hibrido_en_ncc" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = length(google_network_connectivity_spoke.vpn.linked_vpn_tunnels[0].uris) == 2
    error_message = "Los dos túneles deben unirse al hub de NCC."
  }

  assert {
    condition     = google_network_connectivity_spoke.vpn.location == "us-central1"
    error_message = "El spoke híbrido vive en la región de la VPN."
  }
}

run "ip_peer_invalida_se_rechaza" {
  command = plan

  variables {
    ips_peer = ["203.0.113.10", "203.0.113.999"]
  }

  expect_failures = [var.ips_peer]
}

run "ips_peer_repetidas_se_rechazan" {
  command = plan

  variables {
    ips_peer = ["203.0.113.10", "203.0.113.10"]
  }

  expect_failures = [var.ips_peer]
}

run "una_sola_ip_se_rechaza" {
  command = plan

  variables {
    ips_peer = ["203.0.113.10"]
  }

  expect_failures = [var.ips_peer]
}

run "secreto_con_formato_invalido_se_rechaza" {
  command = plan

  variables {
    secreto_psk = "redesaura-vpn-psk"
  }

  expect_failures = [var.secreto_psk]
}
