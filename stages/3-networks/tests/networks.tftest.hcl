mock_provider "google" {
  mock_data "google_secret_manager_secret_version" {
    defaults = {
      secret_data = "psk-de-prueba"
    }
  }
}

mock_provider "google-beta" {}

variables {
  prefijo_empresa = "redesaura"
  proyecto_host   = "redesaura-net-hub"
}

run "contrato_de_salidas" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = output.proyecto_host == "redesaura-net-hub"
    error_message = "proyecto_host debe ser el proyecto net-hub."
  }

  assert {
    condition     = alltrue([for r in [output.red_hub, output.red_spoke] : toset(keys(r)) == toset(["nombre", "id", "self_link"])])
    error_message = "red_hub y red_spoke deben tener la forma { nombre, id, self_link }."
  }

  assert {
    condition     = output.red_hub.nombre == "redesaura-vpc-hub" && output.red_spoke.nombre == "redesaura-vpc-spoke"
    error_message = "Las VPC deben llamarse <prefijo>-vpc-hub y <prefijo>-vpc-spoke."
  }

  assert {
    condition     = alltrue([for s in values(output.subredes) : toset(keys(s)) == toset(["id", "self_link", "region", "cidr", "rangos_secundarios"])])
    error_message = "Cada subred debe tener la forma { id, self_link, region, cidr, rangos_secundarios }."
  }

  assert {
    condition     = output.rango_psa.cidr == "10.10.16.0/20" && output.rango_psa.nombre == "redesaura-psa"
    error_message = "rango_psa debe ser { nombre, cidr } con 10.10.16.0/20."
  }

  assert {
    condition     = output.ip_psc_apis == "10.255.255.10"
    error_message = "El endpoint PSC debe estar en 10.255.255.10."
  }

  assert {
    condition     = output.rangos_control_plane_gke == { us-central1 = "10.10.40.0/28", us-east4 = "10.20.40.0/28" }
    error_message = "Los /28 del control plane de GKE deben seguir el plan IP."
  }

  assert {
    condition     = output.bloque_sandboxes["us-central1"] == "10.10.128.0/17"
    error_message = "5-sandboxes saca sus /22 de 10.10.128.0/17."
  }
}

run "subredes_del_plan_ip" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition = { for n, s in output.subredes : n => s.cidr } == {
      snet-hub-usc1         = "10.10.0.0/24"
      snet-hub-use4         = "10.20.0.0/24"
      snet-ai-platform-usc1 = "10.10.32.0/22"
      snet-ai-platform-use4 = "10.20.32.0/22"
      snet-ai-data-usc1     = "10.10.44.0/24"
    }
    error_message = "Las subredes deben ser exactamente las del plan IP; las de sandbox las crea 5-sandboxes."
  }

  assert {
    condition     = output.subredes["snet-ai-platform-usc1"].rangos_secundarios == tomap({ gke-pods-usc1 = "10.10.64.0/19", gke-services-usc1 = "10.10.36.0/22" })
    error_message = "snet-ai-platform-usc1 debe tener los rangos de GKE del plan."
  }

  assert {
    condition     = output.subredes["snet-ai-platform-use4"].rangos_secundarios == tomap({ gke-pods-use4 = "10.20.64.0/20", gke-services-use4 = "10.20.36.0/22" })
    error_message = "snet-ai-platform-use4 debe tener los rangos de GKE del plan."
  }
}

run "plan_ip_sin_traslapes" {
  command = plan

  assert {
    condition     = length(local.traslapes_plan) == 0
    error_message = "Hay rangos traslapados en el plan IP."
  }

  assert {
    condition     = length(local.rangos_plan) == 20
    error_message = "La revisión de traslapes debe cubrir subredes, secundarios, PSA, PSC, reservas y on-premises."
  }
}

run "traslape_con_onprem_se_rechaza" {
  command = plan

  variables {
    rangos_onprem = ["10.10.0.0/16"]
  }

  expect_failures = [google_compute_shared_vpc_host_project.host]
}

run "vpn_apagada_por_defecto" {
  command = plan

  assert {
    condition     = length(module.vpn) == 0
    error_message = "Sin habilitar_vpn no debe crearse la VPN."
  }
}

run "vpn_encendida" {
  command = plan

  variables {
    habilitar_vpn   = true
    ips_peer_vpn    = ["203.0.113.10", "203.0.113.11"]
    secreto_psk_vpn = "projects/redesaura-security/secrets/redesaura-vpn-psk"
  }

  assert {
    condition     = length(module.vpn) == 1 && length(module.vpn[0].tuneles) == 2
    error_message = "Con habilitar_vpn debe crearse la VPN con dos túneles."
  }

  assert {
    condition     = alltrue([for r in ["10.10.32.0/22", "10.10.64.0/19", "10.20.32.0/22", "10.10.44.0/24", "199.36.153.4/30", "35.199.192.0/19"] : contains(keys(local.rangos_anunciados), r)])
    error_message = "La VPN debe anunciar la plataforma, datos, el VIP restricted y el rango de Cloud DNS."
  }

  assert {
    condition     = !contains(keys(local.rangos_anunciados), "10.10.16.0/20")
    error_message = "La VPN no debe anunciar el rango PSA: on-premises no tiene camino hacia él a través de NCC."
  }

  assert {
    condition = alltrue([
      for anunciado in keys(local.rangos_anunciados) : alltrue([
        for bloque in values(output.bloque_sandboxes) :
        # se traslapan si coinciden al recortar los dos al prefijo más corto
        cidrhost("${split("/", anunciado)[0]}/${min(split("/", anunciado)[1], split("/", bloque)[1])}", 0) != cidrhost("${split("/", bloque)[0]}/${min(split("/", anunciado)[1], split("/", bloque)[1])}", 0)
      ])
    ])
    error_message = "La VPN no debe anunciar a on-premises ningún rango de los bloques de sandboxes."
  }
}

run "vpn_sin_ips_se_rechaza" {
  command = plan

  variables {
    habilitar_vpn   = true
    secreto_psk_vpn = "projects/redesaura-security/secrets/redesaura-vpn-psk"
  }

  expect_failures = [var.ips_peer_vpn]
}

run "ip_peer_invalida_se_rechaza" {
  command = plan

  variables {
    habilitar_vpn   = true
    ips_peer_vpn    = ["203.0.113.10", "no-es-ip"]
    secreto_psk_vpn = "projects/redesaura-security/secrets/redesaura-vpn-psk"
  }

  expect_failures = [var.ips_peer_vpn]
}

run "ips_peer_iguales_se_rechazan" {
  command = plan

  variables {
    habilitar_vpn   = true
    ips_peer_vpn    = ["203.0.113.10", "203.0.113.10"]
    secreto_psk_vpn = "projects/redesaura-security/secrets/redesaura-vpn-psk"
  }

  expect_failures = [var.ips_peer_vpn]
}

run "vpn_sin_secreto_se_rechaza" {
  command = plan

  variables {
    habilitar_vpn = true
    ips_peer_vpn  = ["203.0.113.10", "203.0.113.11"]
  }

  expect_failures = [var.secreto_psk_vpn]
}
