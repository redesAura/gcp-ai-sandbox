locals {
  miembro_funcion = "serviceAccount:${google_service_account.funcion.email}"
  miembro_build   = "serviceAccount:${google_service_account.build.email}"
}

resource "google_pubsub_topic" "avisos" {
  name         = "${var.nombre}-avisos"
  project      = var.proyecto
  kms_key_name = var.llave_pubsub
  labels       = var.etiquetas

  message_storage_policy {
    allowed_persistence_regions = [var.region]
  }
}

# Cloud Billing publica los avisos de presupuesto con esta cuenta
resource "google_pubsub_topic_iam_member" "facturacion" {
  project = var.proyecto
  topic   = google_pubsub_topic.avisos.name
  role    = "roles/pubsub.publisher"
  member  = "serviceAccount:billing-budget-alert@system.gserviceaccount.com"
}

resource "google_service_account" "funcion" {
  project      = var.proyecto
  account_id   = "${trimsuffix(substr(var.nombre, 0, 24), "-")}-fn"
  display_name = "Función de apagado por costo ${var.nombre}"
}

resource "google_service_account" "build" {
  project      = var.proyecto
  account_id   = "${trimsuffix(substr(var.nombre, 0, 24), "-")}-bd"
  display_name = "Compilación de la función ${var.nombre}"
}

resource "google_storage_bucket" "codigo" {
  #checkov:skip=CKV_GCP_62:el acceso a objetos queda en los logs de auditoría de acceso a datos que activa 1-org
  name                        = "${var.nombre}-codigo"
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
      days_since_noncurrent_time = 30
    }
    action {
      type = "Delete"
    }
  }
}

data "archive_file" "codigo" {
  type        = "zip"
  source_dir  = "${path.module}/funcion"
  output_path = "${path.root}/.terraform/cost-guard-funcion.zip"
  excludes    = ["tests/**", "**/__pycache__/**", ".pytest_cache/**"]
}

resource "google_storage_bucket_object" "codigo" {
  # El hash en el nombre fuerza un despliegue nuevo cuando cambia el código
  name   = "funcion-${data.archive_file.codigo.output_md5}.zip"
  bucket = google_storage_bucket.codigo.name
  source = data.archive_file.codigo.output_path
}

resource "google_storage_bucket_iam_member" "build" {
  bucket = google_storage_bucket.codigo.name
  role   = "roles/storage.objectViewer"
  member = local.miembro_build
}

# Artifact Registry exige CMEK en ai-sandbox, así que la imagen no puede ir al repositorio automático gcf-artifacts
resource "google_artifact_registry_repository" "imagenes" {
  project       = var.proyecto
  location      = var.region
  repository_id = "${var.nombre}-imagenes"
  format        = "DOCKER"
  kms_key_name  = var.llave_artifactregistry
  labels        = var.etiquetas
}

resource "google_artifact_registry_repository_iam_member" "build" {
  project    = var.proyecto
  location   = var.region
  repository = google_artifact_registry_repository.imagenes.name
  role       = "roles/artifactregistry.writer"
  member     = local.miembro_build
}

resource "google_project_iam_member" "build" {
  project = var.proyecto
  role    = "roles/logging.logWriter"
  member  = local.miembro_build
}

# Cloud Functions copia el código a su propio bucket gcf-v2-sources-<número>-<región>, cuyo nombre no
# se conoce antes; el build lo lee desde ahí
resource "google_project_iam_member" "build_fuentes" {
  project = var.proyecto
  role    = "roles/storage.objectViewer"
  member  = local.miembro_build
}

# Eventarc valida que la cuenta del disparador pueda usar el proyecto y recibir eventos; sin esto
# crear la función falla con "Caller does not have required permission to use project"
resource "google_project_iam_member" "funcion_eventos" {
  for_each = toset(["roles/eventarc.eventReceiver", "roles/serviceusage.serviceUsageConsumer"])

  project = var.proyecto
  role    = each.value
  member  = local.miembro_funcion
}

resource "google_cloudfunctions2_function" "apagado" {
  name         = "${var.nombre}-apagado"
  project      = var.proyecto
  location     = var.region
  description  = "Detiene GPU, TPU, Workbench, endpoints y trabajos de Vertex AI de un sandbox con el presupuesto agotado o una GPU ociosa"
  kms_key_name = var.llave_artifactregistry
  labels       = var.etiquetas

  build_config {
    runtime           = "python312"
    entry_point       = "manejar"
    docker_repository = google_artifact_registry_repository.imagenes.id
    service_account   = google_service_account.build.id

    source {
      storage_source {
        bucket = google_storage_bucket.codigo.name
        object = google_storage_bucket_object.codigo.name
      }
    }
  }

  service_config {
    service_account_email          = google_service_account.funcion.email
    ingress_settings               = "ALLOW_INTERNAL_ONLY"
    all_traffic_on_latest_revision = true
    min_instance_count             = 0
    max_instance_count             = 3
    available_memory               = "1Gi"
    timeout_seconds                = 540

    environment_variables = {
      REGIONES_VERTEX = join(",", var.regiones_vertex)
      PREFIJO_SANDBOX = var.prefijo_sandbox
    }
  }

  event_trigger {
    trigger_region        = var.region
    event_type            = "google.cloud.pubsub.topic.v1.messagePublished"
    pubsub_topic          = google_pubsub_topic.avisos.id
    service_account_email = google_service_account.funcion.email
    # Los avisos de presupuesto se repiten varias veces al día; reintentar un error permanente solo gasta
    retry_policy = "RETRY_POLICY_DO_NOT_RETRY"
  }

  depends_on = [
    google_artifact_registry_repository_iam_member.build,
    google_storage_bucket_iam_member.build,
    google_project_iam_member.build,
    google_project_iam_member.build_fuentes,
    google_project_iam_member.funcion_eventos,
  ]
}

# Eventarc entrega los mensajes del tópico con la cuenta de la función; nadie más puede invocarla
resource "google_cloud_run_v2_service_iam_member" "disparador" {
  project  = var.proyecto
  location = var.region
  name     = google_cloudfunctions2_function.apagado.name
  role     = "roles/run.invoker"
  member   = local.miembro_funcion
}
