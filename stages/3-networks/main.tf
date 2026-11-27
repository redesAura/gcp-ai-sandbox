locals {
  etiquetas = {
    team        = "plataforma"
    owner       = var.owner
    cost_center = var.cost_center
    expires     = "never"
    managed_by  = "terraform"
  }

  # Plan IP: docs/plan-ip.md
  subredes_hub = {
    snet-hub-usc1 = { region = "us-central1", cidr = "10.10.0.0/24" }
    snet-hub-use4 = { region = "us-east4", cidr = "10.20.0.0/24" }
  }

  subredes_spoke = {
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
    snet-ai-data-usc1 = { region = "us-central1", cidr = "10.10.44.0/24", rangos_secundarios = {} }
  }

  rango_psa   = "10.10.16.0/20"
  ip_psc_apis = "10.255.255.10"

  # Reservas que consumen otras etapas
  rangos_control_plane_gke = {
    us-central1 = "10.10.40.0/28"
    us-east4    = "10.20.40.0/28"
  }
  bloque_sandboxes = {
    us-central1 = "10.10.128.0/17"
    us-east4    = "10.20.128.0/17"
  }
  reservas_proxy_only = {
    snet-hub-usc1-proxy         = "10.10.2.0/23"
    snet-hub-use4-proxy         = "10.20.2.0/23"
    snet-ai-platform-usc1-proxy = "10.10.48.0/23"
    snet-ai-platform-use4-proxy = "10.20.48.0/23"
  }

  rangos_internos = concat(["10.10.0.0/16", "10.20.0.0/16"], var.rangos_onprem)

  rangos_plan = merge(
    { for n, s in local.subredes_hub : n => s.cidr },
    { for n, s in local.subredes_spoke : n => s.cidr },
    merge([for s in values(local.subredes_spoke) : s.rangos_secundarios]...),
    { psa = local.rango_psa, psc-apis = "${local.ip_psc_apis}/32" },
    { for r, c in local.rangos_control_plane_gke : "gke-master-${r}" => c },
    { for r, c in local.bloque_sandboxes : "sandboxes-${r}" => c },
    local.reservas_proxy_only,
    { for i, c in var.rangos_onprem : "onprem-${i}" => c },
  )

  limites_plan = [
    for n, c in local.rangos_plan : {
      nombre = n
      inicio = sum([for i, o in split(".", cidrhost(c, 0)) : tonumber(o) * pow(256, 3 - i)])
      tamano = pow(2, 32 - tonumber(split("/", c)[1]))
    }
  ]

  traslapes_plan = flatten([
    for i, a in local.limites_plan : [
      for b in slice(local.limites_plan, i + 1, length(local.limites_plan)) :
      "${a.nombre} y ${b.nombre}" if a.inicio < b.inicio + b.tamano && b.inicio < a.inicio + a.tamano
    ]
  ])

  # El router de la VPN anuncia solo las subredes del hub; lo demás va como rango personalizado.
  # Los bloques de sandboxes no se anuncian: on-premises no tiene por qué llegar a los equipos.
  # PSA tampoco: NCC no exporta las rutas del peering de servicios hacia el hub.
  rangos_anunciados = merge(
    { for n, s in local.subredes_spoke : s.cidr => n },
    merge([for s in values(local.subredes_spoke) : { for n, c in s.rangos_secundarios : c => n }]...),
    {
      "199.36.153.4/30" = "restricted.googleapis.com"
      "35.199.192.0/19" = "Cloud DNS (reenvío a on-premises)"
    },
  )
}

resource "google_compute_shared_vpc_host_project" "host" {
  project = var.proyecto_host

  lifecycle {
    precondition {
      condition     = length(local.traslapes_plan) == 0
      error_message = "El plan IP tiene rangos traslapados: ${join(", ", local.traslapes_plan)}."
    }
  }
}

module "hub" {
  source = "../../modules/network-hub"

  proyecto           = var.proyecto_host
  prefijo            = var.prefijo_empresa
  subredes           = local.subredes_hub
  rangos_internos    = local.rangos_internos
  red_spoke          = module.spoke.red.self_link
  ip_psc_apis        = local.ip_psc_apis
  dominio_onprem     = var.dominio_onprem
  resolutores_onprem = var.resolutores_onprem
  etiquetas          = local.etiquetas

  depends_on = [google_compute_shared_vpc_host_project.host]
}

module "spoke" {
  source = "../../modules/network-spoke"

  proyecto        = var.proyecto_host
  prefijo         = var.prefijo_empresa
  subredes        = local.subredes_spoke
  regiones_nat    = ["us-central1", "us-east4"]
  rango_psa       = local.rango_psa
  ip_psc_apis     = local.ip_psc_apis
  hub_ncc         = module.hub.hub_ncc
  rangos_internos = local.rangos_internos

  rangos_sandboxes            = values(local.bloque_sandboxes)
  subredes_sin_acceso_sandbox = ["snet-ai-data-usc1"]

  etiquetas = local.etiquetas
}

module "vpn" {
  source = "../../modules/hybrid-connectivity"
  count  = var.habilitar_vpn ? 1 : 0

  proyecto          = var.proyecto_host
  prefijo           = var.prefijo_empresa
  region            = var.region
  red               = module.hub.red.self_link
  hub_ncc           = module.hub.hub_ncc
  ips_peer          = var.ips_peer_vpn
  secreto_psk       = var.secreto_psk_vpn
  rangos_anunciados = local.rangos_anunciados
  etiquetas         = local.etiquetas
}
