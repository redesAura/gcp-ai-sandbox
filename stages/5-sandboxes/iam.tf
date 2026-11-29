locals {
  # Perfil => grupos del equipo; owner_group recibe el perfil lider_equipo
  grupos = {
    for n, e in local.equipos : n => merge(
      { lider_equipo = compact([e.owner_group]) },
      e.groups,
    )
  }

  roles_proyecto = merge([
    for n, perfiles in local.grupos : merge([
      for perfil, grupos in perfiles : merge([
        for g in grupos : {
          for r in lookup(var.roles_por_perfil, perfil, []) : "${n}/${perfil}/${g}/${r}" => {
            equipo  = n
            rol     = r
            miembro = coalesce(var.miembro_unico_equipos, "group:${g}")
          }
        }
      ]...)
    ]...)
  ]...)

  # Quién lee curated: líder, científicos de datos e ingenieros ML, más las cuentas de Workbench y de
  # entrenamiento del equipo. La llave es fija porque el correo de las cuentas se conoce al aplicar
  lectores_datos = {
    for n, e in local.equipos : n => merge(
      { for g in distinct(concat(compact([e.owner_group]), lookup(e.groups, "cientifico_datos", []), lookup(e.groups, "ingeniero_ml", []))) : g => coalesce(var.miembro_unico_equipos, "group:${g}") },
      contains(e.allowed_services, "workbench") ? { sa-workbench = "serviceAccount:${google_service_account.workbench[n].email}" } : {},
      contains(e.allowed_services, "vertex-training") ? { sa-entrenamiento = "serviceAccount:${module.vertex_training[n].cuenta_servicio}" } : {},
    )
  }

  # serviceAccountUser solo sobre las cuentas del equipo, no sobre el proyecto: así nadie actúa como la del agente
  usuarios_cuentas = merge([
    for n, e in local.equipos : merge([
      for g in distinct(concat(lookup(e.groups, "cientifico_datos", []), lookup(e.groups, "ingeniero_ml", []))) : merge(
        contains(e.allowed_services, "workbench") ? { "${n}/sa-workbench/${g}" = { cuenta = google_service_account.workbench[n].name, miembro = coalesce(var.miembro_unico_equipos, "group:${g}") } } : {},
        contains(e.allowed_services, "vertex-training") ? { "${n}/sa-entrenamiento/${g}" = { cuenta = "projects/${module.proyecto[n].project_id}/serviceAccounts/${module.vertex_training[n].cuenta_servicio}", miembro = coalesce(var.miembro_unico_equipos, "group:${g}") } } : {},
      )
    ]...)
  ]...)

  bucket_curated = var.lago_datos.buckets.curated

  lectura_curated = merge([
    for n, e in local.equipos : merge([
      for d in e.data_access : {
        for clave, miembro in local.lectores_datos[n] : "${n}/${d}/${clave}" => {
          prefijo = "${trimprefix(d, "curated/")}/"
          miembro = miembro
        }
      }
    ]...)
  ]...)

  agente_vertex = { for n, e in local.equipos : n => "serviceAccount:service-${module.proyecto[n].numero}@gcp-sa-aiplatform.iam.gserviceaccount.com" }
  agente_run    = { for n, e in local.equipos : n => "serviceAccount:service-${module.proyecto[n].numero}@serverless-robot-prod.iam.gserviceaccount.com" }

  repositorio_docker = regex("^projects/(?P<proyecto>[^/]+)/locations/(?P<region>[^/]+)/repositories/(?P<nombre>[^/]+)$", var.repositorios["docker"])

  lectores_repositorio = merge(
    { for n, e in local.equipos : "${n}/vertex" => local.agente_vertex[n] },
    { for n, e in local.equipos : "${n}/run" => local.agente_run[n] if contains(e.allowed_services, "agents") },
  )

  # gke-gpu no crea un clúster por equipo: los ingenieros ML usan el compartido de ai-platform. Con
  # clusterViewer obtienen credenciales por el endpoint DNS; el acceso a su namespace es RBAC de Kubernetes
  desarrolladores_gke = merge([
    for n, e in local.equipos : {
      for g in lookup(e.groups, "ingeniero_ml", []) : "${n}/${g}" => coalesce(var.miembro_unico_equipos, "group:${g}")
    } if contains(e.allowed_services, "gke-gpu")
  ]...)
}

resource "google_project_iam_member" "perfil" {
  for_each = local.roles_proyecto

  project = module.proyecto[each.value.equipo].project_id
  role    = each.value.rol
  member  = each.value.miembro
}

resource "google_service_account_iam_member" "usuarios_cuentas" {
  for_each = local.usuarios_cuentas

  service_account_id = each.value.cuenta
  role               = "roles/iam.serviceAccountUser"
  member             = each.value.miembro
}

# objectViewer incluye listar, que se evalúa sobre el bucket: la condición deja listar solo bajo el prefijo
resource "google_storage_bucket_iam_member" "curated" {
  for_each = local.lectura_curated

  bucket = local.bucket_curated
  role   = "roles/storage.objectViewer"
  member = each.value.miembro

  condition {
    title       = "curated-${trimsuffix(replace(each.value.prefijo, "/", "-"), "-")}"
    description = "Solo objetos bajo ${each.value.prefijo}"
    expression  = "resource.name.startsWith(\"projects/_/buckets/${local.bucket_curated}/objects/${each.value.prefijo}\") || (resource.type == \"storage.googleapis.com/Bucket\" && api.getAttribute(\"storage.googleapis.com/objectListPrefix\", \"\").startsWith(\"${each.value.prefijo}\"))"
  }
}

resource "google_project_iam_member" "model_armor" {
  for_each = local.equipos

  project = module.proyecto[each.key].project_id
  role    = "roles/modelarmor.user"
  member  = local.agente_vertex[each.key]

  depends_on = [module.proyecto]
}

# Google solo conecta el piso de Model Armor a Vertex AI por proyecto (no en la carpeta), así que cada
# sandbox tiene el suyo con los mismos filtros que la carpeta ai-sandbox
module "piso_model_armor" {
  source   = "../../modules/ai-guardrails/piso"
  for_each = local.equipos

  padre = "projects/${module.proyecto[each.key].project_id}"

  depends_on = [module.proyecto]
}

resource "google_artifact_registry_repository_iam_member" "lector" {
  for_each = local.lectores_repositorio

  project    = local.repositorio_docker.proyecto
  location   = local.repositorio_docker.region
  repository = local.repositorio_docker.nombre
  role       = "roles/artifactregistry.reader"
  member     = each.value

  depends_on = [module.proyecto]
}

resource "google_project_iam_member" "gke_compartido" {
  for_each = local.desarrolladores_gke

  project = var.proyecto_ai_platform
  role    = "roles/container.clusterViewer"
  member  = each.value
}

# Salida directa a la VPC de Cloud Run: project-factory no le da la subred al agente de Cloud Run
resource "google_compute_subnetwork_iam_member" "run" {
  for_each = { for n, e in local.equipos : n => e if contains(e.allowed_services, "agents") }

  project    = var.proyecto_host
  region     = var.region
  subnetwork = google_compute_subnetwork.equipo[each.key].name
  role       = "roles/compute.networkUser"
  member     = local.agente_run[each.key]

  depends_on = [module.proyecto]
}
