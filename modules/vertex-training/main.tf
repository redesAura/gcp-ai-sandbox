locals {
  repositorio = regex("^projects/(?P<proyecto>[^/]+)/locations/(?P<region>[^/]+)/repositories/(?P<nombre>[^/]+)$", var.repositorio)
}

resource "google_storage_bucket" "staging" {
  #checkov:skip=CKV_GCP_62:el acceso a objetos queda en los logs de auditoría de acceso a datos que activa 1-org
  #checkov:skip=CKV_GCP_78:el bucket guarda artefactos temporales de los trabajos; se borran por edad y no necesitan versiones
  name                        = "${var.nombre}-staging"
  project                     = var.proyecto
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true
  labels                      = var.etiquetas

  encryption {
    default_kms_key_name = var.llave_storage
  }

  versioning {
    enabled = false
  }

  lifecycle_rule {
    condition {
      age = var.dias_staging
    }
    action {
      type = "Delete"
    }
  }
}

resource "google_vertex_ai_tensorboard" "tensorboard" {
  display_name = "${var.nombre}-tensorboard"
  project      = var.proyecto
  region       = var.region
  labels       = var.etiquetas

  encryption_spec {
    kms_key_name = var.llave_aiplatform
  }
}

# Experiments usa el metadata store "default"; con CMEK hay que crearlo antes del primer uso
resource "google_vertex_ai_metadata_store" "default" {
  provider = google-beta

  name        = "default"
  description = "Metadatos de Experiments y linaje de ${var.nombre}"
  project     = var.proyecto
  region      = var.region

  encryption_spec {
    kms_key_name = var.llave_aiplatform
  }
}

resource "google_service_account" "entrenamiento" {
  account_id   = var.cuenta_servicio_id
  project      = var.proyecto
  display_name = "Trabajos de entrenamiento de ${var.nombre}"
}

resource "google_project_iam_member" "entrenamiento" {
  for_each = toset(["roles/aiplatform.user", "roles/logging.logWriter"])

  project = var.proyecto
  role    = each.value
  member  = google_service_account.entrenamiento.member
}

resource "google_storage_bucket_iam_member" "staging" {
  bucket = google_storage_bucket.staging.name
  role   = "roles/storage.objectAdmin"
  member = google_service_account.entrenamiento.member
}

resource "google_artifact_registry_repository_iam_member" "lector" {
  project    = local.repositorio.proyecto
  location   = local.repositorio.region
  repository = local.repositorio.nombre
  role       = "roles/artifactregistry.reader"
  member     = google_service_account.entrenamiento.member
}
