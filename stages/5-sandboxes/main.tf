locals {
  sufijo_region = { us-central1 = "usc1", us-east4 = "use4" }[var.region]

  llaves = var.llaves_cmek[var.region]

  apis_base = [
    "compute.googleapis.com",
    "iam.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "cloudquotas.googleapis.com",
    "aiplatform.googleapis.com",
    "modelarmor.googleapis.com",
    "storage.googleapis.com",
    "bigquery.googleapis.com",
  ]

  # Servicio del archivo de equipo => APIs extra
  apis_servicio = {
    workbench = ["notebooks.googleapis.com"]
    agents    = ["run.googleapis.com"]
  }

  sandboxes = {
    for n, e in local.equipos : n => {
      proyecto = "${var.prefijo_empresa}-aisbx-${n}"
      nombre   = "${var.prefijo_empresa}-aisbx-${n}"
      cidr     = try(cidrsubnet(var.bloque_sandboxes[var.region], 5, e.subnet_index), null)
      apis = sort(distinct(concat(
        local.apis_base,
        flatten([for s in e.allowed_services : lookup(local.apis_servicio, s, [])]),
        local.con_tpu[n] ? ["tpu.googleapis.com"] : [],
      )))
      etiquetas = {
        team        = n
        owner       = substr(replace(lower(try(split("@", e.owner_group)[0], "sin-dueno")), "/[^a-z0-9_-]/", "_"), 0, 63)
        cost_center = var.cost_center
        expires     = local.fecha_valida[n] ? e.expires : "invalida"
        managed_by  = "terraform"
      }
    }
  }

  # Agentes que deben existir antes de dar permisos sobre llaves, red o datasets. Storage y BigQuery
  # salen de data sources de project-factory
  identidades = {
    for n, s in local.sandboxes : n => [
      for a in ["aiplatform.googleapis.com", "notebooks.googleapis.com", "run.googleapis.com", "tpu.googleapis.com"] : a if contains(s.apis, a)
    ]
  }
}

module "proyecto" {
  source   = "../../modules/project-factory"
  for_each = local.equipos

  project_id       = local.sandboxes[each.key].proyecto
  carpeta          = var.carpeta_equipos
  billing_account  = var.billing_account
  etiquetas        = local.sandboxes[each.key].etiquetas
  apis             = local.sandboxes[each.key].apis
  identidades      = local.identidades[each.key]
  politica_borrado = "DELETE"
  region           = var.region
  cuotas_gpu       = var.solicitar_cuotas_gpu ? { for f, n in each.value.gpu_quota : f => n if f != "tpu" } : {}
  contacto_cuotas  = var.contacto_cuotas

  proyecto_host = var.proyecto_host
  subredes      = { subred = google_compute_subnetwork.equipo[each.key].id }
}

resource "google_compute_subnetwork" "equipo" {
  for_each = local.equipos

  project                  = var.proyecto_host
  name                     = "${local.sandboxes[each.key].nombre}-snet-${local.sufijo_region}"
  description              = "Subred del sandbox ${each.key}"
  network                  = var.red_spoke.id
  region                   = var.region
  ip_cidr_range            = local.sandboxes[each.key].cidr
  private_ip_google_access = true

  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }

  depends_on = [terraform_data.archivo_equipo]
}

# La spoke niega sandbox a sandbox con prioridad 900; esto deja que el equipo se hable consigo mismo
resource "google_compute_firewall" "intra_equipo" {
  for_each = local.equipos

  project            = var.proyecto_host
  name               = "${local.sandboxes[each.key].nombre}-allow-interno"
  description        = "Tráfico dentro de la subred del sandbox ${each.key}"
  network            = var.red_spoke.id
  direction          = "INGRESS"
  priority           = 800
  source_ranges      = compact([local.sandboxes[each.key].cidr])
  destination_ranges = compact([local.sandboxes[each.key].cidr])

  allow {
    protocol = "all"
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }

  depends_on = [terraform_data.archivo_equipo]
}

resource "google_access_context_manager_service_perimeter_resource" "sandbox" {
  for_each = var.vpc_sc_modo_prueba ? {} : local.equipos

  perimeter_name = var.perimetro_vpc_sc
  resource       = "projects/${module.proyecto[each.key].numero}"
}

resource "google_access_context_manager_service_perimeter_dry_run_resource" "sandbox" {
  for_each = var.vpc_sc_modo_prueba ? local.equipos : {}

  perimeter_name = var.perimetro_vpc_sc
  resource       = "projects/${module.proyecto[each.key].numero}"
}

# El tablero de GPU y tokens de observability lee el alcance de métricas de ai-platform
resource "google_monitoring_monitored_project" "sandbox" {
  for_each = local.equipos

  metrics_scope = "locations/global/metricsScopes/${var.proyecto_ai_platform}"
  name          = module.proyecto[each.key].project_id
}

locals {
  presupuestos = { for n, e in local.equipos : n => { monto_usd = e.monthly_budget_usd, topico = var.cost_guard.topico } }
}

# Los avisos de umbral también llegan al líder del equipo, no solo a los administradores de facturación
resource "google_monitoring_notification_channel" "presupuesto" {
  for_each = local.equipos

  project      = module.proyecto[each.key].project_id
  display_name = "Presupuesto ${local.sandboxes[each.key].nombre}"
  type         = "email"
  labels       = { email_address = var.miembro_unico_equipos == null ? each.value.owner_group : split(":", var.miembro_unico_equipos)[1] }
  user_labels  = local.sandboxes[each.key].etiquetas

  depends_on = [module.proyecto]
}

module "presupuesto" {
  source   = "../../modules/cost-guard/presupuesto"
  for_each = local.presupuestos

  providers = {
    google      = google.cuota
    google-beta = google-beta
  }

  billing_account = var.billing_account
  proyecto        = module.proyecto[each.key].project_id
  numero_proyecto = module.proyecto[each.key].numero
  monto_usd       = each.value.monto_usd
  topico          = each.value.topico

  canales_notificacion = [google_monitoring_notification_channel.presupuesto[each.key].id]
}
