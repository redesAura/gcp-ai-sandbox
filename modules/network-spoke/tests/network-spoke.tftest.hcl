mock_provider "google" {}

variables {
  proyecto = "redesaura-net-hub"
  prefijo  = "redesaura"

  subredes = {
    snet-ai-platform-usc1 = {
      region             = "us-central1"
      cidr               = "10.10.32.0/22"
      rangos_secundarios = { gke-pods-usc1 = "10.10.64.0/19", gke-services-usc1 = "10.10.36.0/22" }
    }
    snet-ai-platform-use4 = {
      region             = "us-east4"
      cidr               = "10.20.32.0/22"
      rangos_secundarios = { gke-pods-use4 = "10.20.64.0/20", gke-services-use4 = "10.20.36.0/22" }
    }
    snet-ai-data-usc1 = { region = "us-central1", cidr = "10.10.44.0/24" }
  }

  regiones_nat    = ["us-central1", "us-east4"]
  rango_psa       = "10.10.16.0/20"
  ip_psc_apis     = "10.255.255.10"
  hub_ncc         = "projects/redesaura-net-hub/locations/global/hubs/redesaura-ncc"
  rangos_internos = ["10.10.0.0/16", "10.20.0.0/16", "172.16.0.0/16"]

  rangos_sandboxes            = ["10.10.128.0/17"]
  subredes_sin_acceso_sandbox = ["snet-ai-data-usc1"]

  etiquetas = {
    team        = "plataforma"
    owner       = "plataforma"
    cost_center = "ti-ia"
    expires     = "never"
    managed_by  = "terraform"
  }
}

run "subredes_privadas_con_flow_logs" {
  command = plan

  assert {
    condition     = length(google_compute_subnetwork.subred) == 3
    error_message = "Se esperan las tres subredes de plataforma y datos."
  }

  assert {
    condition     = alltrue([for s in google_compute_subnetwork.subred : s.private_ip_google_access])
    error_message = "Todas las subredes deben tener Private Google Access."
  }

  assert {
    condition     = alltrue([for s in google_compute_subnetwork.subred : length(s.log_config) == 1])
    error_message = "Todas las subredes deben tener flow logs."
  }

  assert {
    condition     = alltrue([for s in google_compute_subnetwork.subred : s.ipv6_access_type == null])
    error_message = "Las subredes no deben tener acceso IPv6 externo."
  }
}

run "rangos_secundarios_de_gke" {
  command = plan

  assert {
    condition = {
      for r in google_compute_subnetwork.subred["snet-ai-platform-usc1"].secondary_ip_range : r.range_name => r.ip_cidr_range
    } == { gke-pods-usc1 = "10.10.64.0/19", gke-services-usc1 = "10.10.36.0/22" }
    error_message = "snet-ai-platform-usc1 debe tener los rangos de pods y services del plan."
  }

  assert {
    condition = {
      for r in google_compute_subnetwork.subred["snet-ai-platform-use4"].secondary_ip_range : r.range_name => r.ip_cidr_range
    } == { gke-pods-use4 = "10.20.64.0/20", gke-services-use4 = "10.20.36.0/22" }
    error_message = "snet-ai-platform-use4 debe tener los rangos de pods y services del plan."
  }
}

run "private_service_access" {
  command = plan

  assert {
    condition     = google_compute_global_address.psa.address == "10.10.16.0" && google_compute_global_address.psa.prefix_length == 20
    error_message = "El rango PSA debe ser 10.10.16.0/20."
  }

  assert {
    condition     = google_compute_global_address.psa.purpose == "VPC_PEERING" && google_service_networking_connection.psa.service == "servicenetworking.googleapis.com"
    error_message = "PSA debe reservar el rango para peering y conectarlo a servicenetworking."
  }

  assert {
    condition     = output.rango_psa.cidr == "10.10.16.0/20"
    error_message = "La salida rango_psa debe tener el CIDR del plan."
  }
}

run "endpoint_psc_con_vpc_sc" {
  command = plan

  assert {
    condition     = google_compute_global_forwarding_rule.psc_apis.target == "vpc-sc"
    error_message = "El endpoint PSC debe usar el paquete vpc-sc."
  }

  assert {
    condition     = google_compute_global_address.psc_apis.address == "10.255.255.10" && google_compute_global_address.psc_apis.purpose == "PRIVATE_SERVICE_CONNECT"
    error_message = "El endpoint PSC debe estar en 10.255.255.10."
  }

  assert {
    condition     = can(regex("^[a-z][a-z0-9]{0,19}$", google_compute_global_forwarding_rule.psc_apis.name))
    error_message = "El nombre del endpoint PSC admite hasta 20 letras minúsculas o dígitos."
  }
}

run "nat_en_ambas_regiones" {
  command = plan

  assert {
    condition     = toset(keys(google_compute_router_nat.nat)) == toset(["us-central1", "us-east4"])
    error_message = "Debe haber Cloud NAT en us-central1 y us-east4."
  }

  assert {
    condition     = alltrue([for n in google_compute_router_nat.nat : n.log_config[0].enable && n.source_subnetwork_ip_ranges_to_nat == "ALL_SUBNETWORKS_ALL_IP_RANGES"])
    error_message = "Cloud NAT debe registrar y cubrir también las subredes de los sandboxes."
  }
}

run "spoke_unida_al_hub" {
  command = plan

  assert {
    condition     = google_network_connectivity_spoke.spoke.hub == var.hub_ncc && length(google_network_connectivity_spoke.spoke.linked_vpc_network) == 1
    error_message = "La VPC spoke debe unirse al hub de NCC."
  }
}

run "reglas_delegadas_por_la_politica_jerarquica" {
  command = plan

  assert {
    condition     = google_compute_firewall.iap.source_ranges == toset(["35.235.240.0/20"]) && toset(one(google_compute_firewall.iap.allow).ports) == toset(["22", "3389"])
    error_message = "IAP solo debe entrar por 22 y 3389."
  }

  assert {
    condition     = google_compute_firewall.health_checks.source_ranges == toset(["35.191.0.0/16", "130.211.0.0/22"])
    error_message = "Faltan los rangos de health checks."
  }
}

run "psa_demasiado_chico_se_rechaza" {
  command = plan

  variables {
    rango_psa = "10.10.16.0/28"
  }

  expect_failures = [var.rango_psa]
}

run "cidr_invalido_se_rechaza" {
  command = plan

  variables {
    subredes = {
      snet-mala = { region = "us-central1", cidr = "10.10.300.0/24" }
    }
  }

  expect_failures = [var.subredes]
}

run "sandboxes_aislados" {
  command = plan

  assert {
    condition     = google_compute_firewall.deny_entre_sandboxes[0].source_ranges == toset(["10.10.128.0/17"]) && google_compute_firewall.deny_entre_sandboxes[0].destination_ranges == toset(["10.10.128.0/17"])
    error_message = "El tráfico entre sandboxes debe bloquearse."
  }

  assert {
    condition     = google_compute_firewall.deny_sandbox_a_datos[0].source_ranges == toset(["10.10.128.0/17"]) && google_compute_firewall.deny_sandbox_a_datos[0].destination_ranges == toset(["10.10.44.0/24"])
    error_message = "Los sandboxes no deben llegar a snet-ai-data-usc1 por la red."
  }

  assert {
    condition = alltrue([
      for r in [google_compute_firewall.deny_entre_sandboxes[0], google_compute_firewall.deny_sandbox_a_datos[0]] :
      one(r.deny).protocol == "all" && length(r.log_config) == 1 && r.priority < google_compute_firewall.interno.priority
    ])
    error_message = "Las reglas deny deben bloquear todo, registrar y evaluarse antes que allow-interno."
  }
}

run "sandboxes_llegan_a_plataforma_y_psa" {
  command = plan

  assert {
    condition = alltrue([
      for c in ["10.10.32.0/22", "10.10.64.0/19", "10.10.36.0/22", "10.20.32.0/22", "10.10.16.0/20"] :
      !contains(google_compute_firewall.deny_sandbox_a_datos[0].destination_ranges, c)
    ])
    error_message = "Los sandboxes deben seguir llegando a la plataforma (GKE) y a PSA (Vector Search)."
  }
}

run "deny_a_datos_incluye_rangos_secundarios" {
  command = plan

  variables {
    subredes = {
      snet-ai-platform-usc1 = { region = "us-central1", cidr = "10.10.32.0/22" }
      snet-ai-data-usc1 = {
        region             = "us-central1"
        cidr               = "10.10.44.0/24"
        rangos_secundarios = { dataflow-usc1 = "10.10.46.0/24" }
      }
    }
  }

  assert {
    condition     = google_compute_firewall.deny_sandbox_a_datos[0].destination_ranges == toset(["10.10.44.0/24", "10.10.46.0/24"])
    error_message = "El deny hacia datos debe cubrir también los rangos secundarios de la subred."
  }
}

run "sin_bloque_de_sandboxes_no_hay_deny" {
  command = plan

  variables {
    rangos_sandboxes = []
  }

  assert {
    condition     = length(google_compute_firewall.deny_entre_sandboxes) == 0 && length(google_compute_firewall.deny_sandbox_a_datos) == 0
    error_message = "Sin bloque de sandboxes no hay reglas deny."
  }
}

run "rango_interno_abierto_se_rechaza" {
  command = plan

  variables {
    rangos_internos = ["10.10.0.0/16", "0.0.0.0/0"]
  }

  expect_failures = [var.rangos_internos]
}

run "rango_interno_publico_se_rechaza" {
  command = plan

  variables {
    rangos_internos = ["8.8.8.0/24"]
  }

  expect_failures = [var.rangos_internos]
}

run "rango_fuera_de_172_16_12_se_rechaza" {
  command = plan

  variables {
    rangos_internos = ["172.32.0.0/16"]
  }

  expect_failures = [var.rangos_internos]
}

run "rangos_rfc1918_se_aceptan" {
  command = plan

  variables {
    rangos_internos = ["10.0.0.0/8", "172.16.0.0/12", "192.168.10.0/24"]
  }

  assert {
    condition     = length(google_compute_firewall.interno.source_ranges) == 3
    error_message = "Los rangos RFC 1918 deben aceptarse."
  }
}

run "subred_restringida_inexistente_se_rechaza" {
  command = plan

  variables {
    subredes_sin_acceso_sandbox = ["snet-no-existe"]
  }

  expect_failures = [var.subredes_sin_acceso_sandbox]
}
