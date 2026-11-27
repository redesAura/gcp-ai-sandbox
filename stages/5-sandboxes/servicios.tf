# Los servicios dependen de las llaves y del perímetro para no crearse antes de tener permisos
locals {
  con_servicio = {
    for s in local.servicios_validos : s => { for n, e in local.equipos : n => e if contains(e.allowed_services, s) }
  }
}

resource "google_service_account" "workbench" {
  for_each = local.con_servicio["workbench"]

  project      = module.proyecto[each.key].project_id
  account_id   = "sa-workbench"
  display_name = "Workbench del sandbox ${each.key}"
}

resource "google_project_iam_member" "workbench" {
  for_each = merge([
    for n, e in local.con_servicio["workbench"] : {
      for r in ["roles/aiplatform.user", "roles/bigquery.user", "roles/storage.objectUser", "roles/logging.logWriter", "roles/monitoring.metricWriter"] : "${n}/${r}" => { equipo = n, rol = r }
    }
  ]...)

  project = module.proyecto[each.value.equipo].project_id
  role    = each.value.rol
  member  = "serviceAccount:${google_service_account.workbench[each.value.equipo].email}"
}

module "workbench" {
  source   = "../../modules/workbench"
  for_each = local.con_servicio["workbench"]

  proyecto            = module.proyecto[each.key].project_id
  nombre              = "${local.sandboxes[each.key].nombre}-workbench"
  zona                = var.zona
  red                 = var.red_spoke.id
  subred              = google_compute_subnetwork.equipo[each.key].id
  llave_compute       = local.llaves["compute"]
  cuenta_servicio     = google_service_account.workbench[each.key].email
  minutos_inactividad = var.workbench_idle_minutes
  etiquetas           = local.sandboxes[each.key].etiquetas

  depends_on = [module.proyecto, google_kms_crypto_key_iam_member.cmek, google_access_context_manager_service_perimeter_resource.sandbox, google_access_context_manager_service_perimeter_dry_run_resource.sandbox]
}

module "vertex_training" {
  source   = "../../modules/vertex-training"
  for_each = local.con_servicio["vertex-training"]

  proyecto         = module.proyecto[each.key].project_id
  region           = var.region
  nombre           = local.sandboxes[each.key].nombre
  repositorio      = var.repositorios["docker"]
  llave_aiplatform = local.llaves["aiplatform"]
  llave_storage    = local.llaves["storage"]
  etiquetas        = local.sandboxes[each.key].etiquetas

  depends_on = [module.proyecto, google_kms_crypto_key_iam_member.cmek, google_access_context_manager_service_perimeter_resource.sandbox, google_access_context_manager_service_perimeter_dry_run_resource.sandbox]
}

# El lado consumidor de PSC se agrega con adjunto_servicio después del primer despliegue de un modelo
module "vertex_endpoints" {
  source   = "../../modules/vertex-endpoints"
  for_each = local.con_servicio["vertex-endpoints"]

  proyecto         = module.proyecto[each.key].project_id
  region           = var.region
  nombre           = "${local.sandboxes[each.key].nombre}-endpoint"
  llave_aiplatform = local.llaves["aiplatform"]
  tabla_registro   = var.vertex.tabla_registro
  red              = var.red_spoke.id
  subred           = google_compute_subnetwork.equipo[each.key].id
  etiquetas        = local.sandboxes[each.key].etiquetas

  depends_on = [module.proyecto, google_kms_crypto_key_iam_member.cmek, google_access_context_manager_service_perimeter_resource.sandbox, google_access_context_manager_service_perimeter_dry_run_resource.sandbox, google_bigquery_dataset_iam_member.registro_peticiones]
}

module "vector_search" {
  source   = "../../modules/vector-search"
  for_each = local.con_servicio["vector-search"]

  proyecto  = module.proyecto[each.key].project_id
  region    = var.region
  nombre    = local.sandboxes[each.key].nombre
  red       = var.red_spoke.id
  subred    = google_compute_subnetwork.equipo[each.key].id
  etiquetas = local.sandboxes[each.key].etiquetas

  depends_on = [module.proyecto, google_kms_crypto_key_iam_member.cmek, google_access_context_manager_service_perimeter_resource.sandbox, google_access_context_manager_service_perimeter_dry_run_resource.sandbox]
}

module "agents" {
  source   = "../../modules/agents"
  for_each = local.con_servicio["agents"]

  proyecto            = module.proyecto[each.key].project_id
  region              = var.region
  nombre              = "${local.sandboxes[each.key].nombre}-agente"
  imagen              = lookup(var.imagenes_agentes, each.key, var.imagen_agente_inicial)
  subred              = google_compute_subnetwork.equipo[each.key].id
  llave_run           = local.llaves["run"]
  invocadores         = [for g in distinct(concat(compact([each.value.owner_group]), lookup(each.value.groups, "cientifico_datos", []), lookup(each.value.groups, "ingeniero_ml", []))) : "group:${g}"]
  servicios_aprobados = lookup(var.servicios_aprobados_agentes, each.key, [])
  etiquetas           = local.sandboxes[each.key].etiquetas

  depends_on = [module.proyecto, google_kms_crypto_key_iam_member.cmek, google_access_context_manager_service_perimeter_resource.sandbox, google_access_context_manager_service_perimeter_dry_run_resource.sandbox, google_compute_subnetwork_iam_member.run, google_artifact_registry_repository_iam_member.lector]
}

resource "google_service_account" "tpu" {
  for_each = { for n, e in local.equipos : n => e if local.con_tpu[n] }

  project      = module.proyecto[each.key].project_id
  account_id   = "sa-tpu"
  display_name = "TPU del sandbox ${each.key}"
}

resource "google_project_iam_member" "tpu" {
  for_each = merge([
    for n, e in local.equipos : {
      for r in ["roles/storage.objectUser", "roles/logging.logWriter"] : "${n}/${r}" => { equipo = n, rol = r }
    } if local.con_tpu[n]
  ]...)

  project = module.proyecto[each.value.equipo].project_id
  role    = each.value.rol
  member  = "serviceAccount:${google_service_account.tpu[each.value.equipo].email}"
}

module "tpu" {
  source   = "../../modules/tpu"
  for_each = { for n, e in local.equipos : n => e if local.con_tpu[n] }

  proyecto        = module.proyecto[each.key].project_id
  nombre          = "${local.sandboxes[each.key].nombre}-tpu"
  zona            = var.zona
  tipo_acelerador = "v5litepod-${each.value.gpu_quota["tpu"]}"
  version_runtime = var.version_runtime_tpu
  red             = var.red_spoke.id
  subred          = google_compute_subnetwork.equipo[each.key].id
  spot            = true
  cuenta_servicio = google_service_account.tpu[each.key].email
  etiquetas       = local.sandboxes[each.key].etiquetas

  depends_on = [module.proyecto, google_kms_crypto_key_iam_member.cmek, google_access_context_manager_service_perimeter_resource.sandbox, google_access_context_manager_service_perimeter_dry_run_resource.sandbox]
}
