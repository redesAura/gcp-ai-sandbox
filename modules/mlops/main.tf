locals {
  repositorios = { for f in var.formatos : lower(f) => f }

  miembro_pipelines = "serviceAccount:${google_service_account.pipelines.email}"

  lectura_repositorios = merge(
    { for r in keys(local.repositorios) : "${r}/cuenta-pipelines" => { repo = r, rol = "roles/artifactregistry.reader", miembro = local.miembro_pipelines } },
    { for par in setproduct(keys(local.repositorios), var.escritores_repositorios) : "${par[0]}/roles/artifactregistry.writer/${par[1]}" => { repo = par[0], rol = "roles/artifactregistry.writer", miembro = par[1] } },
  )
}

resource "google_artifact_registry_repository" "repo" {
  for_each = local.repositorios

  repository_id = "${var.nombre}-${each.key}"
  project       = var.proyecto
  location      = var.region
  format        = each.value
  mode          = "STANDARD_REPOSITORY"
  description   = "Repositorio ${each.key} de MLOps"
  kms_key_name  = var.llave_artifactregistry
  labels        = var.etiquetas

  # Una etiqueta de imagen siempre apunta al mismo digest, para que el linaje no cambie
  dynamic "docker_config" {
    for_each = each.value == "DOCKER" ? [1] : []
    content {
      immutable_tags = true
    }
  }
}

resource "google_storage_bucket" "pipelines" {
  #checkov:skip=CKV_GCP_62:el acceso a objetos queda en los logs de auditoría de acceso a datos que activa 1-org
  name                        = "${var.nombre}-pipelines"
  project                     = var.proyecto
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false
  labels                      = var.etiquetas

  encryption {
    default_kms_key_name = var.llave_storage
  }

  versioning {
    enabled = true
  }

  soft_delete_policy {
    retention_duration_seconds = 604800 # 7 días
  }

  lifecycle_rule {
    condition {
      days_since_noncurrent_time = var.dias_version_no_actual
    }
    action {
      type = "Delete"
    }
  }
}

# Vertex AI Pipelines registra el linaje en el metadata store "default" de la región;
# si no existe, lo crea sin CMEK en la primera ejecución
resource "google_vertex_ai_metadata_store" "default" {
  provider = google-beta

  name        = "default"
  project     = var.proyecto
  region      = var.region
  description = "Linaje de pipelines, modelos y datasets"

  encryption_spec {
    kms_key_name = var.llave_aiplatform
  }
}

resource "google_vertex_ai_feature_online_store" "tienda" {
  count = var.feature_store ? 1 : 0

  name    = replace("${var.nombre}-features", "-", "_")
  project = var.proyecto
  region  = var.region
  labels  = var.etiquetas

  optimized {}

  dedicated_serving_endpoint {
    private_service_connect_config {
      enable_private_service_connect = true
      project_allowlist              = length(var.proyectos_feature_store) > 0 ? var.proyectos_feature_store : [var.proyecto]
    }
  }
}

resource "google_service_account" "pipelines" {
  project      = var.proyecto
  account_id   = "${trimsuffix(substr(var.nombre, 0, 20), "-")}-pipelines"
  display_name = "Vertex AI Pipelines (${var.nombre})"
}

resource "google_project_iam_member" "pipelines" {
  for_each = toset(["roles/aiplatform.user", "roles/logging.logWriter"])

  project = var.proyecto
  role    = each.value
  member  = local.miembro_pipelines
}

resource "google_storage_bucket_iam_member" "pipelines" {
  bucket = google_storage_bucket.pipelines.name
  role   = "roles/storage.objectUser"
  member = local.miembro_pipelines
}

resource "google_artifact_registry_repository_iam_member" "repo" {
  for_each = local.lectura_repositorios

  project    = var.proyecto
  location   = var.region
  repository = google_artifact_registry_repository.repo[each.value.repo].name
  role       = each.value.rol
  member     = each.value.miembro
}

resource "google_service_account_iam_member" "usuarios" {
  for_each = toset(var.usuarios_pipelines)

  service_account_id = google_service_account.pipelines.name
  role               = "roles/iam.serviceAccountUser"
  member             = each.value
}
