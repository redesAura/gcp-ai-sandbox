mock_provider "google" {}

variables {
  proyecto = "redesaura-net-hub"
  prefijo  = "redesaura"

  subredes = {
    snet-hub-usc1 = { region = "us-central1", cidr = "10.10.0.0/24" }
    snet-hub-use4 = { region = "us-east4", cidr = "10.20.0.0/24" }
  }

  rangos_internos = ["10.10.0.0/16", "10.20.0.0/16", "172.16.0.0/16"]
  red_spoke       = "https://www.googleapis.com/compute/v1/projects/redesaura-net-hub/global/networks/redesaura-vpc-spoke"
  ip_psc_apis     = "10.255.255.10"

  etiquetas = {
    team        = "plataforma"
    owner       = "plataforma"
    cost_center = "ti-ia"
    expires     = "never"
    managed_by  = "terraform"
  }
}

run "vpc_sin_salida_a_internet" {
  command = plan

  assert {
    condition     = google_compute_network.hub.auto_create_subnetworks == false && google_compute_network.hub.delete_default_routes_on_create == true
    error_message = "La VPC hub debe ser custom y no crear la ruta por defecto a Internet."
  }

  assert {
    condition     = google_compute_route.vip_restricted.dest_range == "199.36.153.4/30"
    error_message = "La única salida del hub es la ruta al VIP restricted.googleapis.com."
  }
}

run "subredes_privadas_con_flow_logs" {
  command = plan

  assert {
    condition     = google_compute_subnetwork.subred["snet-hub-usc1"].ip_cidr_range == "10.10.0.0/24" && google_compute_subnetwork.subred["snet-hub-use4"].ip_cidr_range == "10.20.0.0/24"
    error_message = "Los CIDR del hub deben seguir el plan IP."
  }

  assert {
    condition     = alltrue([for s in google_compute_subnetwork.subred : s.private_ip_google_access])
    error_message = "Todas las subredes deben tener Private Google Access."
  }

  assert {
    condition     = alltrue([for s in google_compute_subnetwork.subred : length(s.log_config) == 1])
    error_message = "Todas las subredes deben tener flow logs."
  }
}

run "hub_ncc_y_spoke_del_hub" {
  command = plan

  assert {
    condition     = google_network_connectivity_hub.hub.preset_topology == "MESH"
    error_message = "El hub de NCC debe usar topología mesh."
  }

  assert {
    condition     = google_network_connectivity_spoke.hub.location == "global" && length(google_network_connectivity_spoke.hub.linked_vpc_network) == 1
    error_message = "La VPC hub debe estar unida al hub de NCC como spoke de VPC."
  }
}

run "dns_de_apis_google" {
  command = plan

  assert {
    condition     = length(google_dns_managed_zone.google) == 12
    error_message = "Se esperan googleapis.com, pkg.dev, gcr.io y los tres dominios de Workbench para la spoke y para el hub."
  }

  assert {
    condition     = google_dns_record_set.a["googleapis-psc"].name == "restricted.googleapis.com." && google_dns_record_set.a["googleapis-psc"].rrdatas == tolist(["10.255.255.10"])
    error_message = "En la spoke restricted.googleapis.com debe resolver al endpoint PSC."
  }

  assert {
    condition     = one(google_dns_managed_zone.google["googleapis-psc"].private_visibility_config[0].networks).network_url == var.red_spoke
    error_message = "La zona que apunta al PSC debe ser visible para la VPC spoke."
  }

  assert {
    condition     = google_dns_record_set.a["googleapis-vip"].rrdatas == tolist(["199.36.153.4", "199.36.153.5", "199.36.153.6", "199.36.153.7"])
    error_message = "En el hub restricted.googleapis.com debe resolver al VIP restricted."
  }

  assert {
    condition     = google_dns_record_set.cname["googleapis-psc"].name == "*.googleapis.com." && google_dns_record_set.cname["googleapis-psc"].rrdatas == tolist(["restricted.googleapis.com."])
    error_message = "*.googleapis.com debe ser CNAME de restricted.googleapis.com."
  }

  assert {
    condition     = alltrue([for z in google_dns_managed_zone.google : z.visibility == "private"])
    error_message = "Las zonas de APIs de Google deben ser privadas."
  }
}

run "dns_del_proxy_de_workbench" {
  command = plan

  assert {
    condition = alltrue([
      for d in ["notebooks.cloud.google.com.", "notebooks.googleusercontent.com.", "kernels.googleusercontent.com."] :
      length([for z in google_dns_managed_zone.google : z if z.dns_name == d]) == 2
    ])
    error_message = "notebooks.cloud.google.com, notebooks.googleusercontent.com y kernels.googleusercontent.com necesitan zona en la spoke y en el hub."
  }

  assert {
    condition     = google_dns_record_set.a["kernels-usercnt-psc"].rrdatas == tolist(["10.255.255.10"]) && google_dns_record_set.cname["kernels-usercnt-psc"].name == "*.kernels.googleusercontent.com."
    error_message = "En la spoke los dominios de Workbench deben apuntar al endpoint PSC."
  }

  assert {
    condition     = google_dns_record_set.a["notebooks-cloud-vip"].rrdatas == tolist(["199.36.153.4", "199.36.153.5", "199.36.153.6", "199.36.153.7"]) && google_dns_record_set.cname["notebooks-cloud-vip"].rrdatas == tolist(["notebooks.cloud.google.com."])
    error_message = "En el hub los dominios de Workbench deben apuntar al VIP restricted."
  }
}

run "politica_dns_de_entrada" {
  command = plan

  assert {
    condition     = google_dns_policy.entrada.enable_inbound_forwarding && google_dns_policy.entrada.enable_logging
    error_message = "El hub debe recibir consultas de on-premises y registrarlas."
  }
}

run "sin_dominio_no_hay_reenvio" {
  command = plan

  assert {
    condition     = length(google_dns_managed_zone.onprem) == 0 && length(google_dns_managed_zone.onprem_peering) == 0
    error_message = "Sin dominio_onprem no deben crearse las zonas de reenvío ni de peering."
  }
}

run "reenvio_a_onprem" {
  command = apply # con mock es simulado, no crea nada

  variables {
    dominio_onprem     = "corp.empresa.com."
    resolutores_onprem = ["172.16.0.53", "172.16.0.54"]
  }

  assert {
    condition     = length(google_dns_managed_zone.onprem[0].forwarding_config[0].target_name_servers) == 2
    error_message = "La zona de reenvío debe apuntar a los dos resolutores."
  }

  assert {
    condition     = one(google_dns_managed_zone.onprem[0].private_visibility_config[0].networks).network_url == google_compute_network.hub.self_link
    error_message = "La zona de reenvío solo debe ser visible para el hub, que tiene la ruta de vuelta desde on-premises."
  }

  assert {
    condition     = google_dns_managed_zone.onprem_peering[0].dns_name == "corp.empresa.com." && one(google_dns_managed_zone.onprem_peering[0].private_visibility_config[0].networks).network_url == var.red_spoke
    error_message = "La spoke debe resolver el dominio on-premises con una zona de peering propia."
  }

  assert {
    condition     = google_dns_managed_zone.onprem_peering[0].peering_config[0].target_network[0].network_url == google_compute_network.hub.self_link
    error_message = "La zona de peering de la spoke debe apuntar al hub."
  }
}

run "dominio_sin_resolutores_se_rechaza" {
  command = plan

  variables {
    dominio_onprem = "corp.empresa.com."
  }

  expect_failures = [var.resolutores_onprem]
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

  assert {
    condition     = google_compute_firewall.interno.source_ranges == toset(var.rangos_internos)
    error_message = "El tráfico interno debe limitarse a los rangos internos."
  }
}

run "etiquetas_obligatorias" {
  command = plan

  variables {
    etiquetas = { team = "plataforma" }
  }

  expect_failures = [var.etiquetas]
}
