locals {
  # registro: nombre que recibe la IP; los demás nombres del dominio son CNAME hacia él
  dominios_google = {
    googleapis = { dns = "googleapis.com.", registro = "restricted.googleapis.com." }
    pkg-dev    = { dns = "pkg.dev.", registro = "pkg.dev." }
    gcr-io     = { dns = "gcr.io.", registro = "gcr.io." }
    # El proxy de Workbench bajo VPC-SC
    notebooks-cloud   = { dns = "notebooks.cloud.google.com.", registro = "notebooks.cloud.google.com." }
    notebooks-usercnt = { dns = "notebooks.googleusercontent.com.", registro = "notebooks.googleusercontent.com." }
    kernels-usercnt   = { dns = "kernels.googleusercontent.com.", registro = "kernels.googleusercontent.com." }
  }

  # La spoke usa el endpoint PSC. El hub (y on-premises por la política de entrada)
  # no tiene ruta a ese endpoint, así que usa el VIP restricted por la VPN.
  vistas = {
    psc = { red = var.red_spoke, ips = [var.ip_psc_apis] }
    vip = { red = google_compute_network.hub.self_link, ips = [for i in range(4) : cidrhost(local.vip_restricted, i)] }
  }

  zonas_google = merge([
    for vista, v in local.vistas : {
      for dominio, d in local.dominios_google : "${dominio}-${vista}" => merge(d, v)
    }
  ]...)
}

resource "google_dns_managed_zone" "google" {
  for_each = local.zonas_google

  project     = var.proyecto
  name        = "${var.prefijo}-${each.key}"
  dns_name    = each.value.dns
  description = "Resuelve ${each.value.dns} hacia IP privadas de las APIs de Google"
  visibility  = "private"
  labels      = var.etiquetas

  private_visibility_config {
    networks {
      network_url = each.value.red
    }
  }
}

resource "google_dns_record_set" "a" {
  for_each = local.zonas_google

  project      = var.proyecto
  managed_zone = google_dns_managed_zone.google[each.key].name
  name         = each.value.registro
  type         = "A"
  ttl          = 300
  rrdatas      = each.value.ips
}

resource "google_dns_record_set" "cname" {
  for_each = local.zonas_google

  project      = var.proyecto
  managed_zone = google_dns_managed_zone.google[each.key].name
  name         = "*.${each.value.dns}"
  type         = "CNAME"
  ttl          = 300
  rrdatas      = [each.value.registro]
}

resource "google_dns_managed_zone" "onprem" {
  count = var.dominio_onprem == null ? 0 : 1

  project     = var.proyecto
  name        = "${var.prefijo}-onprem"
  dns_name    = var.dominio_onprem
  description = "Reenvía ${var.dominio_onprem} a los resolutores on-premises"
  visibility  = "private"
  labels      = var.etiquetas

  # Solo el hub: la respuesta de on-premises vuelve a 35.199.192.0/19 por la VPN del hub
  private_visibility_config {
    networks {
      network_url = google_compute_network.hub.self_link
    }
  }

  forwarding_config {
    dynamic "target_name_servers" {
      for_each = var.resolutores_onprem
      content {
        ipv4_address    = target_name_servers.value
        forwarding_path = "private"
      }
    }
  }
}

resource "google_dns_managed_zone" "onprem_peering" {
  count = var.dominio_onprem == null ? 0 : 1

  project     = var.proyecto
  name        = "${var.prefijo}-onprem-peering"
  dns_name    = var.dominio_onprem
  description = "La spoke resuelve ${var.dominio_onprem} a través del hub"
  visibility  = "private"
  labels      = var.etiquetas

  private_visibility_config {
    networks {
      network_url = var.red_spoke
    }
  }

  peering_config {
    target_network {
      network_url = google_compute_network.hub.self_link
    }
  }
}

resource "google_dns_policy" "entrada" {
  project                   = var.proyecto
  name                      = "${var.prefijo}-vpc-hub-entrada"
  description               = "Recibe consultas DNS de on-premises y registra las consultas"
  enable_inbound_forwarding = true
  enable_logging            = true

  networks {
    network_url = google_compute_network.hub.self_link
  }
}
