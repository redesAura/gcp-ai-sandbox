mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      email  = "sa-vertex-training@redesaura-aisbx-analitica.iam.gserviceaccount.com"
      member = "serviceAccount:sa-vertex-training@redesaura-aisbx-analitica.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google-beta" {}

variables {
  proyecto         = "redesaura-aisbx-analitica"
  nombre           = "redesaura-aisbx-analitica"
  repositorio      = "projects/redesaura-ai-platform/locations/us-central1/repositories/entrenamiento"
  llave_aiplatform = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/aiplatform"
  llave_storage    = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/storage"

  etiquetas = {
    team        = "analitica"
    owner       = "gcp-ai-analitica"
    cost_center = "cc-ia"
    expires     = "2027-03-31"
    managed_by  = "terraform"
  }
}

run "cmek_en_todo" {
  command = plan

  assert {
    condition     = google_storage_bucket.staging.encryption[0].default_kms_key_name == var.llave_storage
    error_message = "El bucket de staging debe usar la llave de storage."
  }

  assert {
    condition     = google_vertex_ai_tensorboard.tensorboard.encryption_spec[0].kms_key_name == var.llave_aiplatform
    error_message = "TensorBoard debe usar la llave de aiplatform."
  }

  assert {
    condition     = google_vertex_ai_metadata_store.default.encryption_spec[0].kms_key_name == var.llave_aiplatform
    error_message = "El metadata store debe usar la llave de aiplatform."
  }

  assert {
    condition     = google_vertex_ai_metadata_store.default.name == "default"
    error_message = "Experiments usa el metadata store default."
  }
}

run "bucket_privado_con_limpieza" {
  command = plan

  assert {
    condition     = google_storage_bucket.staging.uniform_bucket_level_access && google_storage_bucket.staging.public_access_prevention == "enforced"
    error_message = "El bucket debe tener acceso uniforme y prevención de acceso público."
  }

  assert {
    condition     = one([for r in google_storage_bucket.staging.lifecycle_rule : one(r.condition).age if one(r.action).type == "Delete"]) == 30
    error_message = "Los objetos de staging se borran a los 30 días por defecto."
  }

  assert {
    condition     = google_storage_bucket.staging.labels["team"] == "analitica" && google_vertex_ai_tensorboard.tensorboard.labels["expires"] == "2027-03-31"
    error_message = "Los recursos deben llevar las etiquetas."
  }
}

run "cuenta_de_servicio_con_roles_minimos" {
  command = plan

  assert {
    condition     = toset([for m in google_project_iam_member.entrenamiento : m.role]) == toset(["roles/aiplatform.user", "roles/logging.logWriter"])
    error_message = "En el proyecto la cuenta solo recibe aiplatform.user y logging.logWriter."
  }

  assert {
    condition     = length([for m in google_project_iam_member.entrenamiento : m if contains(["roles/owner", "roles/editor"], m.role)]) == 0
    error_message = "La cuenta de entrenamiento no puede ser owner ni editor."
  }

  assert {
    condition     = google_storage_bucket_iam_member.staging.role == "roles/storage.objectAdmin"
    error_message = "La cuenta administra objetos solo en el bucket de staging."
  }

  assert {
    condition = (
      google_artifact_registry_repository_iam_member.lector.project == "redesaura-ai-platform" &&
      google_artifact_registry_repository_iam_member.lector.location == "us-central1" &&
      google_artifact_registry_repository_iam_member.lector.repository == "entrenamiento" &&
      google_artifact_registry_repository_iam_member.lector.role == "roles/artifactregistry.reader"
    )
    error_message = "La cuenta solo lee el repositorio de imágenes que se le pasa."
  }
}

run "salidas" {
  command = apply

  assert {
    condition     = output.cuenta_servicio == "sa-vertex-training@redesaura-aisbx-analitica.iam.gserviceaccount.com"
    error_message = "La salida debe ser el correo de la cuenta de entrenamiento."
  }

  assert {
    condition     = output.bucket == "redesaura-aisbx-analitica-staging"
    error_message = "El bucket se llama <nombre>-staging."
  }
}

run "repositorio_invalido_falla" {
  command = plan

  variables {
    repositorio = "us-central1-docker.pkg.dev/redesaura-ai-platform/entrenamiento"
  }

  expect_failures = [var.repositorio]
}

run "llave_invalida_falla" {
  command = plan

  variables {
    llave_aiplatform = "aiplatform"
  }

  expect_failures = [var.llave_aiplatform]
}

run "etiquetas_incompletas_fallan" {
  command = plan

  variables {
    etiquetas = { team = "analitica" }
  }

  expect_failures = [var.etiquetas]
}
