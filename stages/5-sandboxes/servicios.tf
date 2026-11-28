# Los servicios dependen de las llaves y del perímetro para no crearse antes de tener permisos
locals {
  # La imagen inicial vive en el repositorio compartido para no salir del perímetro
  imagen_agente_inicial = coalesce(var.imagen_agente_inicial, "${var.urls_repositorios["docker"]}/agente-inicial:latest")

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
  tipo_maquina        = var.maquina_workbench
  disco_datos_gb      = var.disco_datos_workbench_gb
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

# Registro de peticiones y respuestas de los endpoints, en el propio sandbox para que ningún equipo
# vea los prompts de otro. Vertex AI crea la tabla y exige que no exista
resource "google_bigquery_dataset" "registro" {
  for_each = local.con_servicio["vertex-endpoints"]

  project                         = module.proyecto[each.key].project_id
  dataset_id                      = "${replace(local.sandboxes[each.key].nombre, "-", "_")}_registro"
  location                        = var.region
  description                     = "Registro de peticiones y respuestas de los endpoints del sandbox ${each.key}"
  default_partition_expiration_ms = var.prompt_log_retention_days * 24 * 60 * 60 * 1000
  delete_contents_on_destroy      = true
  labels                          = local.sandboxes[each.key].etiquetas

  default_encryption_configuration {
    kms_key_name = local.llaves["bigquery"]
  }

  depends_on = [google_kms_crypto_key_iam_member.cmek, google_access_context_manager_service_perimeter_resource.sandbox, google_access_context_manager_service_perimeter_dry_run_resource.sandbox]
}

resource "google_bigquery_dataset_iam_member" "registro" {
  for_each = merge([
    for n, e in local.con_servicio["vertex-endpoints"] : merge(
      { "${n}/vertex" = { equipo = n, rol = "roles/bigquery.dataEditor", miembro = local.agente_vertex[n] } },
      { for m in var.lectores_registro : "${n}/${m}" => { equipo = n, rol = "roles/bigquery.dataViewer", miembro = m } },
    )
  ]...)

  project    = module.proyecto[each.value.equipo].project_id
  dataset_id = google_bigquery_dataset.registro[each.value.equipo].dataset_id
  role       = each.value.rol
  member     = each.value.miembro

  depends_on = [module.proyecto]
}

# El lado consumidor de PSC se crea cuando plataforma pone el service attachment en adjuntos_psc_endpoints
module "vertex_endpoints" {
  source   = "../../modules/vertex-endpoints"
  for_each = local.con_servicio["vertex-endpoints"]

  proyecto         = module.proyecto[each.key].project_id
  region           = var.region
  nombre           = "${local.sandboxes[each.key].nombre}-endpoint"
  llave_aiplatform = local.llaves["aiplatform"]
  tabla_registro   = "bq://${module.proyecto[each.key].project_id}.${google_bigquery_dataset.registro[each.key].dataset_id}.${replace(local.sandboxes[each.key].nombre, "-", "_")}_endpoint"
  adjunto_servicio = lookup(var.adjuntos_psc_endpoints, each.key, null)
  red              = var.red_spoke.id
  subred           = google_compute_subnetwork.equipo[each.key].id
  etiquetas        = local.sandboxes[each.key].etiquetas

  depends_on = [module.proyecto, google_kms_crypto_key_iam_member.cmek, google_access_context_manager_service_perimeter_resource.sandbox, google_access_context_manager_service_perimeter_dry_run_resource.sandbox, google_bigquery_dataset_iam_member.registro]
}

# Un adjunto para un equipo sin el servicio se quedaría sin usar o rompería el plan con un índice inválido
resource "terraform_data" "adjuntos_psc" {
  count = length(var.adjuntos_psc_endpoints) + length(var.adjuntos_psc_vector_search) > 0 ? 1 : 0

  input = merge(var.adjuntos_psc_endpoints, var.adjuntos_psc_vector_search)

  lifecycle {
    precondition {
      condition     = alltrue([for n in keys(var.adjuntos_psc_endpoints) : contains(keys(local.con_servicio["vertex-endpoints"]), n)])
      error_message = "adjuntos_psc_endpoints solo admite equipos con vertex-endpoints en allowed_services."
    }

    precondition {
      condition     = alltrue([for n in keys(var.adjuntos_psc_vector_search) : contains(keys(local.con_servicio["vector-search"]), n)])
      error_message = "adjuntos_psc_vector_search solo admite equipos con vector-search en allowed_services."
    }
  }
}

# Vector Search no se crea con Terraform (ver README); aquí solo va el lado consumidor de PSC hacia
# el index endpoint del equipo, porque ningún perfil crea recursos de red
locals {
  psc_vector_search = { for n, a in var.adjuntos_psc_vector_search : n => a if contains(keys(local.con_servicio["vector-search"]), n) }
}

resource "google_compute_address" "psc_vector_search" {
  for_each = local.psc_vector_search

  project      = module.proyecto[each.key].project_id
  name         = "${local.sandboxes[each.key].nombre}-vs-psc"
  region       = var.region
  address_type = "INTERNAL"
  subnetwork   = google_compute_subnetwork.equipo[each.key].id
  labels       = local.sandboxes[each.key].etiquetas

  depends_on = [terraform_data.adjuntos_psc]
}

resource "google_compute_forwarding_rule" "psc_vector_search" {
  for_each = local.psc_vector_search

  project               = module.proyecto[each.key].project_id
  name                  = "${local.sandboxes[each.key].nombre}-vs-psc"
  region                = var.region
  network               = var.red_spoke.id
  ip_address            = google_compute_address.psc_vector_search[each.key].id
  target                = each.value
  load_balancing_scheme = ""
  labels                = local.sandboxes[each.key].etiquetas
}

module "agents" {
  source   = "../../modules/agents"
  for_each = local.con_servicio["agents"]

  proyecto            = module.proyecto[each.key].project_id
  region              = var.region
  nombre              = "${local.sandboxes[each.key].nombre}-agente"
  imagen              = lookup(var.imagenes_agentes, each.key, local.imagen_agente_inicial)
  subred              = google_compute_subnetwork.equipo[each.key].id
  llave_run           = local.llaves["run"]
  invocadores         = distinct([for g in distinct(concat(compact([each.value.owner_group]), lookup(each.value.groups, "cientifico_datos", []), lookup(each.value.groups, "ingeniero_ml", []))) : coalesce(var.miembro_unico_equipos, "group:${g}")])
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
