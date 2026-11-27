mock_provider "google" {
  mock_resource "google_pubsub_topic" {
    defaults = {
      id = "projects/redesaura-ai-platform/topics/redesaura-cost-guard-avisos"
    }
  }

  mock_resource "google_service_account" {
    defaults = {
      email = "redesaura-cost-guard-fn@redesaura-ai-platform.iam.gserviceaccount.com"
      id    = "projects/redesaura-ai-platform/serviceAccounts/redesaura-cost-guard-fn@redesaura-ai-platform.iam.gserviceaccount.com"
    }
  }

  mock_resource "google_artifact_registry_repository" {
    defaults = {
      id = "projects/redesaura-ai-platform/locations/us-central1/repositories/redesaura-cost-guard-imagenes"
    }
  }
}

mock_provider "google-beta" {}

mock_provider "archive" {
  mock_data "archive_file" {
    defaults = {
      output_md5  = "0123456789abcdef0123456789abcdef"
      output_path = ".terraform/cost-guard-funcion.zip"
    }
  }
}

variables {
  proyecto               = "redesaura-ai-platform"
  nombre                 = "redesaura-cost-guard"
  prefijo_sandbox        = "redesaura-aisbx-"
  llave_pubsub           = "projects/redesaura-security/locations/us-central1/keyRings/ai-sandbox/cryptoKeys/pubsub"
  llave_storage          = "projects/redesaura-security/locations/us-central1/keyRings/ai-sandbox/cryptoKeys/storage"
  llave_artifactregistry = "projects/redesaura-security/locations/us-central1/keyRings/ai-sandbox/cryptoKeys/artifactregistry"

  etiquetas = {
    team        = "plataforma"
    owner       = "equipo-plataforma"
    cost_center = "cc-ia"
    expires     = "never"
    managed_by  = "terraform"
  }
}

run "topico_con_cmek_y_publicacion_de_facturacion" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = google_pubsub_topic.avisos.kms_key_name == var.llave_pubsub
    error_message = "El tópico debe cifrarse con la llave de pubsub."
  }

  assert {
    condition     = google_pubsub_topic.avisos.message_storage_policy[0].allowed_persistence_regions == toset(["us-central1"])
    error_message = "Los mensajes deben quedarse en la región."
  }

  assert {
    condition     = google_pubsub_topic_iam_member.facturacion.role == "roles/pubsub.publisher" && google_pubsub_topic_iam_member.facturacion.member == "serviceAccount:billing-budget-alert@system.gserviceaccount.com"
    error_message = "Cloud Billing debe poder publicar los avisos de presupuesto."
  }

  assert {
    condition     = output.topico == "projects/redesaura-ai-platform/topics/redesaura-cost-guard-avisos"
    error_message = "La salida topico es el ID del tópico."
  }
}

run "codigo_en_bucket_cmek_privado" {
  command = plan

  assert {
    condition = (
      google_storage_bucket.codigo.encryption[0].default_kms_key_name == var.llave_storage &&
      google_storage_bucket.codigo.public_access_prevention == "enforced" &&
      google_storage_bucket.codigo.uniform_bucket_level_access
    )
    error_message = "El bucket del código debe usar CMEK y ser privado."
  }

  assert {
    condition     = google_storage_bucket_object.codigo.name == "funcion-0123456789abcdef0123456789abcdef.zip"
    error_message = "El objeto lleva el hash del código para redesplegar cuando cambia."
  }

  assert {
    condition     = google_artifact_registry_repository.imagenes.kms_key_name == var.llave_artifactregistry && google_artifact_registry_repository.imagenes.format == "DOCKER"
    error_message = "La imagen de la función va a un repositorio con CMEK."
  }
}

run "funcion_python_con_cmek" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = google_cloudfunctions2_function.apagado.build_config[0].runtime == "python312" && google_cloudfunctions2_function.apagado.build_config[0].entry_point == "manejar"
    error_message = "La función corre en Python 3.12 con el punto de entrada manejar."
  }

  assert {
    condition     = google_cloudfunctions2_function.apagado.kms_key_name == var.llave_artifactregistry
    error_message = "La función debe usar CMEK."
  }

  assert {
    condition     = google_cloudfunctions2_function.apagado.build_config[0].docker_repository == google_artifact_registry_repository.imagenes.id
    error_message = "La imagen debe ir al repositorio con CMEK."
  }

  assert {
    condition     = google_cloudfunctions2_function.apagado.build_config[0].source[0].storage_source[0].bucket == google_storage_bucket.codigo.name
    error_message = "El código sale del bucket con CMEK."
  }

  assert {
    condition     = google_cloudfunctions2_function.apagado.service_config[0].environment_variables["REGIONES_VERTEX"] == "us-central1,us-east4"
    error_message = "La función debe recibir las regiones de Vertex AI."
  }

  assert {
    condition     = google_cloudfunctions2_function.apagado.labels["managed_by"] == "terraform"
    error_message = "La función lleva las etiquetas obligatorias."
  }
}

run "solo_la_dispara_el_topico" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition = (
      google_cloudfunctions2_function.apagado.event_trigger[0].event_type == "google.cloud.pubsub.topic.v1.messagePublished" &&
      google_cloudfunctions2_function.apagado.event_trigger[0].pubsub_topic == google_pubsub_topic.avisos.id
    )
    error_message = "La función se dispara con los mensajes del tópico."
  }

  assert {
    condition     = google_cloudfunctions2_function.apagado.service_config[0].ingress_settings == "ALLOW_INTERNAL_ONLY"
    error_message = "La función no debe aceptar tráfico de Internet."
  }

  assert {
    condition = (
      google_cloud_run_v2_service_iam_member.disparador.role == "roles/run.invoker" &&
      google_cloud_run_v2_service_iam_member.disparador.member == "serviceAccount:${google_service_account.funcion.email}"
    )
    error_message = "Solo la cuenta del disparador puede invocar la función."
  }

  assert {
    condition     = google_cloudfunctions2_function.apagado.event_trigger[0].service_account_email == google_service_account.funcion.email
    error_message = "El disparador usa la cuenta de la función."
  }
}

run "roles_para_la_carpeta" {
  command = plan

  assert {
    condition = toset(output.roles_carpeta) == toset([
      "roles/compute.instanceAdmin.v1",
      "roles/notebooks.admin",
      "roles/container.clusterAdmin",
      "roles/aiplatform.user",
    ])
    error_message = "La función necesita detener VM y Workbench, redimensionar node pools y retirar modelos."
  }

  assert {
    condition     = google_project_iam_member.build.role == "roles/logging.logWriter" && google_project_iam_member.build.member == "serviceAccount:${google_service_account.build.email}"
    error_message = "La cuenta de compilación solo necesita escribir logs en el proyecto."
  }
}

run "llave_invalida_falla" {
  command = plan

  variables {
    llave_pubsub = "pubsub"
  }

  expect_failures = [var.llave_pubsub]
}

run "region_vertex_invalida_falla" {
  command = plan

  variables {
    regiones_vertex = ["europe-west4"]
  }

  expect_failures = [var.regiones_vertex]
}

run "falta_etiqueta_falla" {
  command = plan

  variables {
    etiquetas = { team = "plataforma" }
  }

  expect_failures = [var.etiquetas]
}

run "funcion_solo_actua_en_sandboxes" {
  command = plan

  assert {
    condition     = google_cloudfunctions2_function.apagado.service_config[0].environment_variables["PREFIJO_SANDBOX"] == "redesaura-aisbx-"
    error_message = "La función debe recibir el prefijo de los proyectos de sandbox."
  }
}

run "prefijo_sin_aisbx_falla" {
  command = plan

  variables {
    prefijo_sandbox = "redesaura-"
  }

  expect_failures = [var.prefijo_sandbox]
}
