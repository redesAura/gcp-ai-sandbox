mock_provider "google" {
  mock_data "google_project" {
    defaults = {
      number = "123456789012"
    }
  }
}

variables {
  proyecto       = "redesaura-ai-data"
  bucket_raw     = "redesaura-aisbx-datos-raw"
  bucket_curated = "redesaura-aisbx-datos-curated"
  llave_bigquery = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/bigquery"

  etiquetas = {
    team        = "plataforma"
    owner       = "equipo-datos"
    cost_center = "ti-ia"
    expires     = "never"
    managed_by  = "terraform"
  }
}

run "plantilla_con_los_infotypes" {
  command = plan

  assert {
    condition     = toset([for t in google_data_loss_prevention_inspect_template.datos_personales.inspect_config[0].info_types : t.name]) == toset(var.tipos_info)
    error_message = "La plantilla de inspección debe buscar todos los infoTypes de tipos_info."
  }

  assert {
    condition     = contains([for t in google_data_loss_prevention_inspect_template.datos_personales.inspect_config[0].info_types : t.name], "MEXICO_CURP_NUMBER")
    error_message = "Por defecto se busca la CURP."
  }

  assert {
    condition     = google_data_loss_prevention_deidentify_template.reemplazo.deidentify_config[0].info_type_transformations[0].transformations[0].primitive_transformation[0].replace_with_info_type_config == true
    error_message = "La anonimización debe reemplazar cada hallazgo por su infoType."
  }
}

run "disparador_lee_raw_y_escribe_curated" {
  command = plan

  assert {
    condition     = google_data_loss_prevention_job_trigger.anonimizar_raw.inspect_job[0].storage_config[0].cloud_storage_options[0].file_set[0].url == "gs://redesaura-aisbx-datos-raw/**"
    error_message = "El disparador debe inspeccionar todo el bucket raw."
  }

  assert {
    condition     = google_data_loss_prevention_job_trigger.anonimizar_raw.inspect_job[0].actions[0].deidentify[0].cloud_storage_output == "gs://redesaura-aisbx-datos-curated/"
    error_message = "La copia anonimizada debe ir al bucket curated."
  }

  assert {
    condition     = google_data_loss_prevention_job_trigger.anonimizar_raw.triggers[0].schedule[0].recurrence_period_duration == "86400s"
    error_message = "Por defecto el disparador corre cada 24 h."
  }

  assert {
    condition     = google_data_loss_prevention_job_trigger.anonimizar_raw.parent == "projects/redesaura-ai-data/locations/us-central1"
    error_message = "El disparador debe ser regional, junto a sus plantillas."
  }
}

run "curated_se_verifica_con_dlp" {
  command = plan

  assert {
    condition     = google_data_loss_prevention_job_trigger.verificar_curated.inspect_job[0].storage_config[0].cloud_storage_options[0].file_set[0].url == "gs://redesaura-aisbx-datos-curated/**"
    error_message = "El segundo disparador debe inspeccionar curated."
  }

  assert {
    condition     = google_data_loss_prevention_job_trigger.verificar_curated.inspect_job[0].actions[0].save_findings[0].output_config[0].table[0].table_id == "hallazgos_curated"
    error_message = "Los hallazgos de curated deben guardarse en BigQuery."
  }

  assert {
    condition     = length([for a in google_data_loss_prevention_job_trigger.verificar_curated.inspect_job[0].actions : a if length(a.deidentify) > 0]) == 0
    error_message = "La verificación no debe escribir nada."
  }
}

run "hallazgos_con_cmek" {
  command = plan

  assert {
    condition     = google_bigquery_dataset.hallazgos.default_encryption_configuration[0].kms_key_name == var.llave_bigquery
    error_message = "El dataset de hallazgos debe cifrarse con CMEK."
  }

  assert {
    condition     = google_bigquery_dataset_iam_member.agente_dlp.member == "serviceAccount:service-123456789012@dlp-api.iam.gserviceaccount.com"
    error_message = "El agente de DLP debe poder escribir hallazgos."
  }
}

run "salidas" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = output.agente_dlp == "service-123456789012@dlp-api.iam.gserviceaccount.com"
    error_message = "agente_dlp debe salir del número de proyecto."
  }

  assert {
    condition     = google_data_loss_prevention_job_trigger.anonimizar_raw.inspect_job[0].inspect_template_name == output.plantillas.inspeccion
    error_message = "El disparador debe usar la plantilla de inspección del módulo."
  }

  assert {
    condition     = google_data_loss_prevention_job_trigger.anonimizar_raw.inspect_job[0].actions[0].deidentify[0].transformation_config[0].deidentify_template == output.plantillas.anonimizacion
    error_message = "El disparador debe usar la plantilla de anonimización del módulo."
  }
}

run "sin_infotypes_falla" {
  command = plan

  variables {
    tipos_info = []
  }

  expect_failures = [var.tipos_info]
}

run "horario_menor_a_un_dia_falla" {
  command = plan

  variables {
    horario = "3600s"
  }

  expect_failures = [var.horario]
}

run "bucket_con_gs_falla" {
  command = plan

  variables {
    bucket_raw = "gs://redesaura-aisbx-datos-raw"
  }

  expect_failures = [var.bucket_raw]
}
