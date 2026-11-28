mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      name  = "projects/redesaura-ai-platform/serviceAccounts/redesaura-mlops-pipelines@redesaura-ai-platform.iam.gserviceaccount.com"
      email = "redesaura-mlops-pipelines@redesaura-ai-platform.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google-beta" {}

variables {
  proyecto               = "redesaura-ai-platform"
  nombre                 = "redesaura-mlops"
  llave_artifactregistry = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/artifactregistry"
  llave_storage          = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/storage"
  llave_aiplatform       = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/aiplatform"

  usuarios_pipelines      = ["group:gcp-ai-ml@empresa.com"]
  escritores_repositorios = ["serviceAccount:sa-ci@redesaura-seed.iam.gserviceaccount.com"]

  etiquetas = {
    team        = "plataforma"
    owner       = "equipo-ml"
    cost_center = "ti-ia"
    expires     = "never"
    managed_by  = "terraform"
  }
}

run "repositorios_docker_y_kfp_con_cmek" {
  command = plan

  assert {
    condition     = toset(keys(google_artifact_registry_repository.repo)) == toset(["docker", "kfp"])
    error_message = "Por defecto se crean los repositorios docker y kfp."
  }

  assert {
    condition     = alltrue([for r in google_artifact_registry_repository.repo : r.kms_key_name == var.llave_artifactregistry])
    error_message = "Los repositorios deben cifrarse con la llave de Artifact Registry."
  }

  assert {
    condition     = google_artifact_registry_repository.repo["docker"].format == "DOCKER" && google_artifact_registry_repository.repo["kfp"].format == "KFP"
    error_message = "Cada repositorio debe tener su formato."
  }

  assert {
    condition     = google_artifact_registry_repository.repo["docker"].docker_config[0].immutable_tags
    error_message = "Las etiquetas de imagen deben ser inmutables para conservar el linaje."
  }

  assert {
    condition     = alltrue([for r in google_artifact_registry_repository.repo : r.labels["managed_by"] == "terraform"])
    error_message = "Los repositorios deben llevar las etiquetas."
  }
}

run "bucket_de_pipelines_cerrado_versionado_y_con_cmek" {
  command = plan

  assert {
    condition     = google_storage_bucket.pipelines.encryption[0].default_kms_key_name == var.llave_storage
    error_message = "El bucket debe cifrarse con la llave de storage."
  }

  assert {
    condition     = google_storage_bucket.pipelines.public_access_prevention == "enforced" && google_storage_bucket.pipelines.uniform_bucket_level_access
    error_message = "El bucket debe tener acceso uniforme y prevención de acceso público."
  }

  assert {
    condition     = google_storage_bucket.pipelines.versioning[0].enabled
    error_message = "El bucket debe tener versionado para el linaje de artefactos."
  }
}

run "metadata_store_default_con_cmek" {
  command = plan

  assert {
    condition     = google_vertex_ai_metadata_store.default.name == "default" && google_vertex_ai_metadata_store.default.encryption_spec[0].kms_key_name == var.llave_aiplatform
    error_message = "El metadata store default debe cifrarse con la llave de aiplatform."
  }
}

run "feature_store_optimizado_y_privado" {
  command = plan

  variables {
    feature_store = true
  }

  assert {
    condition     = length(google_vertex_ai_feature_online_store.tienda) == 1 && length(google_vertex_ai_feature_online_store.tienda[0].optimized) == 1
    error_message = "Con feature_store = true se crea una tienda en línea optimizada."
  }

  assert {
    condition     = google_vertex_ai_feature_online_store.tienda[0].dedicated_serving_endpoint[0].private_service_connect_config[0].enable_private_service_connect
    error_message = "La tienda en línea solo debe atender por Private Service Connect."
  }

  assert {
    condition     = google_vertex_ai_feature_online_store.tienda[0].name == "redesaura_mlops_features"
    error_message = "El nombre de la tienda solo admite [a-z0-9_]."
  }
}

run "sin_feature_store_por_defecto" {
  command = plan

  assert {
    condition     = length(google_vertex_ai_feature_online_store.tienda) == 0 && output.feature_store == null && output.adjunto_psc_feature_store == null
    error_message = "Por defecto no se crea la tienda: no admite CMEK en el proveedor 6.50."
  }
}

run "cuenta_de_pipelines_con_permisos_minimos" {
  command = apply

  assert {
    condition     = toset([for m in google_project_iam_member.pipelines : m.role]) == toset(["roles/aiplatform.user", "roles/logging.logWriter"])
    error_message = "La cuenta de pipelines solo recibe aiplatform.user y logging.logWriter en el proyecto."
  }

  assert {
    condition     = length(google_service_account.pipelines.account_id) <= 30
    error_message = "El ID de la cuenta de servicio no puede pasar de 30 caracteres."
  }

  assert {
    condition     = length([for m in google_artifact_registry_repository_iam_member.repo : m if m.role == "roles/artifactregistry.writer"]) == 2
    error_message = "Los escritores reciben artifactregistry.writer en cada repositorio."
  }

  assert {
    condition     = alltrue([for m in google_artifact_registry_repository_iam_member.repo : !contains(["allUsers", "allAuthenticatedUsers"], m.member)])
    error_message = "Ningún repositorio puede ser público."
  }
}

run "formato_desconocido_falla" {
  command = plan

  variables {
    formatos = ["DOCKER", "NPM"]
  }

  expect_failures = [var.formatos]
}

run "llave_invalida_falla" {
  command = plan

  variables {
    llave_aiplatform = "aiplatform"
  }

  expect_failures = [var.llave_aiplatform]
}

run "miembro_publico_falla" {
  command = plan

  variables {
    escritores_repositorios = ["allUsers"]
  }

  expect_failures = [var.escritores_repositorios]
}
