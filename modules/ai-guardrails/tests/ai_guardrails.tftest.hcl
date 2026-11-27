mock_provider "google" {}

mock_provider "google-beta" {}

variables {
  proyecto       = "redesaura-ai-platform"
  nombre         = "redesaura-guardrails"
  carpeta        = "folders/123456789012"
  llave_bigquery = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/bigquery"

  escritores_registro = ["serviceAccount:service-111111111111@gcp-sa-aiplatform.iam.gserviceaccount.com"]
  lectores_registro   = ["group:gcp-ai-revisores@empresa.com"]

  etiquetas = {
    team        = "plataforma"
    owner       = "equipo-ml"
    cost_center = "ti-ia"
    expires     = "never"
    managed_by  = "terraform"
  }
}

run "plantilla_bloquea_inyeccion_y_datos_sensibles" {
  command = plan

  assert {
    condition     = google_model_armor_template.plantilla.template_metadata[0].enforcement_type == "INSPECT_AND_BLOCK"
    error_message = "La plantilla debe inspeccionar y bloquear."
  }

  assert {
    condition     = google_model_armor_template.plantilla.filter_config[0].pi_and_jailbreak_filter_settings[0].filter_enforcement == "ENABLED"
    error_message = "El filtro de inyección de prompts y jailbreak debe estar activo."
  }

  assert {
    condition     = google_model_armor_template.plantilla.filter_config[0].sdp_settings[0].basic_config[0].filter_enforcement == "ENABLED"
    error_message = "La detección de datos sensibles debe estar activa."
  }

  assert {
    condition     = google_model_armor_template.plantilla.filter_config[0].malicious_uri_filter_settings[0].filter_enforcement == "ENABLED"
    error_message = "La detección de URIs maliciosas debe estar activa."
  }

  assert {
    condition     = toset([for f in google_model_armor_template.plantilla.filter_config[0].rai_settings[0].rai_filters : f.filter_type]) == toset(["HATE_SPEECH", "HARASSMENT", "SEXUALLY_EXPLICIT", "DANGEROUS"])
    error_message = "La plantilla debe filtrar odio, acoso, contenido sexual y contenido peligroso."
  }

  assert {
    condition     = alltrue([for f in google_model_armor_template.plantilla.filter_config[0].rai_settings[0].rai_filters : f.confidence_level == "MEDIUM_AND_ABOVE"])
    error_message = "Los filtros de IA responsable usan confianza media por defecto."
  }

  assert {
    condition     = google_model_armor_template.plantilla.location == "us-central1"
    error_message = "La plantilla vive en la región principal."
  }
}

run "piso_en_la_carpeta_para_vertex_ai" {
  command = plan

  assert {
    condition     = google_model_armor_floorsetting.piso.parent == var.carpeta && google_model_armor_floorsetting.piso.enable_floor_setting_enforcement
    error_message = "El piso debe aplicarse en la carpeta ai-sandbox."
  }

  assert {
    condition     = contains(google_model_armor_floorsetting.piso.integrated_services, "AI_PLATFORM") && google_model_armor_floorsetting.piso.ai_platform_floor_setting[0].inspect_and_block
    error_message = "Vertex AI debe inspeccionar y bloquear con el piso."
  }

  assert {
    condition     = google_model_armor_floorsetting.piso.filter_config[0].pi_and_jailbreak_filter_settings[0].filter_enforcement == "ENABLED" && google_model_armor_floorsetting.piso.filter_config[0].sdp_settings[0].basic_config[0].filter_enforcement == "ENABLED"
    error_message = "El piso debe bloquear inyección de prompts y fuga de datos sensibles."
  }
}

run "registro_con_cmek_y_90_dias" {
  command = plan

  assert {
    condition     = google_bigquery_dataset.registro.default_encryption_configuration[0].kms_key_name == var.llave_bigquery && google_bigquery_table.registro.encryption_configuration[0].kms_key_name == var.llave_bigquery
    error_message = "El dataset y la tabla de registro deben usar la llave de BigQuery."
  }

  assert {
    condition     = google_bigquery_table.registro.time_partitioning[0].expiration_ms == 7776000000 && google_bigquery_dataset.registro.default_partition_expiration_ms == 7776000000
    error_message = "Por defecto el registro se guarda 90 días."
  }

  assert {
    condition     = google_bigquery_table.registro.time_partitioning[0].field == "logging_time"
    error_message = "La tabla se particiona por logging_time."
  }

  assert {
    condition     = output.tabla_registro == "bq://redesaura-ai-platform.redesaura_guardrails_registro.peticiones_respuestas"
    error_message = "tabla_registro debe tener la forma bq://<proyecto>.<dataset>.<tabla>."
  }
}

run "retencion_configurable" {
  command = plan

  variables {
    dias_retencion = 30
  }

  assert {
    condition     = google_bigquery_table.registro.time_partitioning[0].expiration_ms == 2592000000
    error_message = "La expiración de particiones sale de dias_retencion."
  }
}

run "permisos_del_registro_sin_acceso_publico" {
  command = plan

  assert {
    condition     = google_bigquery_dataset_iam_member.escritores["serviceAccount:service-111111111111@gcp-sa-aiplatform.iam.gserviceaccount.com"].role == "roles/bigquery.dataEditor"
    error_message = "El agente de Vertex AI debe poder escribir el registro."
  }

  assert {
    condition     = google_bigquery_dataset_iam_member.lectores["group:gcp-ai-revisores@empresa.com"].role == "roles/bigquery.dataViewer"
    error_message = "Los revisores solo leen el registro."
  }
}

run "retencion_cero_falla" {
  command = plan

  variables {
    dias_retencion = 0
  }

  expect_failures = [var.dias_retencion]
}

run "confianza_desconocida_falla" {
  command = plan

  variables {
    nivel_confianza = "MEDIUM"
  }

  expect_failures = [var.nivel_confianza]
}

run "carpeta_invalida_falla" {
  command = plan

  variables {
    carpeta = "123456789012"
  }

  expect_failures = [var.carpeta]
}

run "lector_publico_falla" {
  command = plan

  variables {
    lectores_registro = ["allAuthenticatedUsers"]
  }

  expect_failures = [var.lectores_registro]
}
