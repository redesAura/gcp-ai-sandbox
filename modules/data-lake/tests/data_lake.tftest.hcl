mock_provider "google" {}

variables {
  proyecto       = "redesaura-ai-data"
  nombre         = "redesaura-aisbx-datos"
  llave_storage  = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/storage"
  llave_bigquery = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/bigquery"

  etiquetas = {
    team        = "plataforma"
    owner       = "equipo-datos"
    cost_center = "ti-ia"
    expires     = "never"
    managed_by  = "terraform"
  }

  lectores_curated = ["group:gcp-ai-analitica-ds@empresa.com"]
  escritores_raw   = ["serviceAccount:ingesta@redesaura-ai-data.iam.gserviceaccount.com"]
  cuentas_dlp      = ["serviceAccount:service-123456789012@dlp-api.iam.gserviceaccount.com"]

  sensibilidad = {
    raw     = "tagValues/111"
    curated = "tagValues/333"
  }
}

run "buckets_cerrados_y_con_cmek" {
  command = plan

  assert {
    condition     = alltrue([for b in google_storage_bucket.zona : b.encryption[0].default_kms_key_name == var.llave_storage])
    error_message = "Ambos buckets deben cifrarse con la llave de storage."
  }

  assert {
    condition     = alltrue([for b in google_storage_bucket.zona : b.public_access_prevention == "enforced" && b.uniform_bucket_level_access])
    error_message = "Los buckets deben tener acceso uniforme y prevención de acceso público."
  }

  assert {
    condition     = alltrue([for b in google_storage_bucket.zona : b.versioning[0].enabled && b.soft_delete_policy[0].retention_duration_seconds >= 86400])
    error_message = "Versionado y soft delete deben estar activos para cumplir RPO de 24 h."
  }

  assert {
    condition     = google_storage_bucket.zona["raw"].name == "redesaura-aisbx-datos-raw" && google_storage_bucket.zona["curated"].name == "redesaura-aisbx-datos-curated"
    error_message = "Los buckets deben llamarse <nombre>-raw y <nombre>-curated."
  }

  assert {
    condition     = alltrue([for b in google_storage_bucket.zona : alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(b.labels), k)])])
    error_message = "Los buckets deben llevar las etiquetas obligatorias."
  }
}

run "datasets_con_cmek_e_ids_validos" {
  command = plan

  assert {
    condition     = alltrue([for d in google_bigquery_dataset.zona : d.default_encryption_configuration[0].kms_key_name == var.llave_bigquery])
    error_message = "Ambos datasets deben cifrarse con la llave de BigQuery."
  }

  assert {
    condition     = alltrue([for d in google_bigquery_dataset.zona : can(regex("^[A-Za-z0-9_]+$", d.dataset_id))])
    error_message = "Los IDs de dataset solo pueden tener letras, números y guiones bajos."
  }

  assert {
    condition     = alltrue([for d in google_bigquery_dataset.zona : d.max_time_travel_hours == "168"])
    error_message = "Time travel debe cubrir 7 días."
  }
}

run "raw_no_la_leen_los_lectores_de_curated" {
  command = plan

  assert {
    condition     = length([for k, m in google_storage_bucket_iam_member.zona : k if m.bucket == "redesaura-aisbx-datos-raw" && contains(var.lectores_curated, m.member)]) == 0
    error_message = "Los lectores de curated no deben tener permisos en el bucket raw."
  }

  assert {
    condition     = length([for k, m in google_bigquery_dataset_iam_member.zona : k if m.dataset_id == "redesaura_aisbx_datos_raw" && contains(var.lectores_curated, m.member)]) == 0
    error_message = "Los lectores de curated no deben tener permisos en el dataset raw."
  }

  assert {
    condition     = toset([for m in google_storage_bucket_iam_member.zona : m.member if m.bucket == "redesaura-aisbx-datos-raw" && m.role == "roles/storage.objectViewer"]) == toset(var.cuentas_dlp)
    error_message = "Solo las cuentas de DLP leen el bucket raw."
  }
}

run "raw_solo_lo_leen_las_cuentas_dlp" {
  command = plan

  assert {
    condition     = alltrue([for m in google_storage_bucket_iam_member.zona : m.role == "roles/storage.objectCreator" if m.bucket == "redesaura-aisbx-datos-raw" && !contains(var.cuentas_dlp, m.member)])
    error_message = "Fuera de las cuentas de DLP, en el bucket raw solo se puede crear objetos."
  }

  assert {
    condition     = alltrue([for m in google_bigquery_dataset_iam_member.zona : m.role == "projects/redesaura-ai-data/roles/cargaDatosRaw" if m.dataset_id == "redesaura_aisbx_datos_raw" && !contains(var.cuentas_dlp, m.member)])
    error_message = "Fuera de las cuentas de DLP, en el dataset raw solo se puede cargar datos."
  }

  assert {
    condition     = !contains(google_project_iam_custom_role.carga_raw.permissions, "bigquery.tables.getData") && contains(google_project_iam_custom_role.carga_raw.permissions, "bigquery.tables.updateData")
    error_message = "El rol de carga debe poder escribir tablas pero no leer sus datos."
  }

  assert {
    condition     = toset([for m in google_project_iam_member.trabajos_carga_raw : m.role]) == toset(["roles/bigquery.jobUser"]) && length(google_project_iam_member.trabajos_carga_raw) == length(var.escritores_raw)
    error_message = "Los escritores de raw necesitan bigquery.jobUser para los trabajos de carga."
  }
}

run "curated_solo_lo_escribe_dlp" {
  command = plan

  assert {
    condition     = alltrue([for m in google_storage_bucket_iam_member.zona : m.role == "roles/storage.objectViewer" if m.bucket == "redesaura-aisbx-datos-curated" && contains(var.lectores_curated, m.member)])
    error_message = "Los lectores de curated solo pueden leer."
  }

  assert {
    condition     = toset([for m in google_storage_bucket_iam_member.zona : m.member if m.bucket == "redesaura-aisbx-datos-curated" && m.role != "roles/storage.objectViewer"]) == toset(var.cuentas_dlp)
    error_message = "Solo las cuentas de DLP escriben en el bucket curated."
  }

  assert {
    condition     = toset([for m in google_bigquery_dataset_iam_member.zona : m.member if m.dataset_id == "redesaura_aisbx_datos_curated" && m.role != "roles/bigquery.dataViewer"]) == toset(var.cuentas_dlp)
    error_message = "Solo las cuentas de DLP escriben en el dataset curated."
  }
}

run "tags_de_sensibilidad_por_zona" {
  command = plan

  assert {
    condition     = google_tags_location_tag_binding.bucket["raw"].tag_value == "tagValues/111" && google_tags_location_tag_binding.bucket["raw"].parent == "//storage.googleapis.com/projects/_/buckets/redesaura-aisbx-datos-raw"
    error_message = "El bucket raw debe llevar su tag de sensibilidad."
  }

  assert {
    condition     = google_tags_location_tag_binding.dataset["curated"].parent == "//bigquery.googleapis.com/projects/redesaura-ai-data/datasets/redesaura_aisbx_datos_curated"
    error_message = "El dataset curated debe llevar su tag de sensibilidad."
  }
}

run "salidas" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = output.buckets.curated == "redesaura-aisbx-datos-curated" && output.datasets.raw == "redesaura_aisbx_datos_raw"
    error_message = "Las salidas deben dar bucket y dataset por zona."
  }
}

run "lector_publico_falla" {
  command = plan

  variables {
    lectores_curated = ["allUsers"]
  }

  expect_failures = [var.lectores_curated]
}

run "etiquetas_incompletas_fallan" {
  command = plan

  variables {
    etiquetas = { team = "plataforma" }
  }

  expect_failures = [var.etiquetas]
}

run "zona_de_sensibilidad_desconocida_falla" {
  command = plan

  variables {
    sensibilidad = { staging = "tagValues/111" }
  }

  expect_failures = [var.sensibilidad]
}

run "nombre_invalido_falla" {
  command = plan

  variables {
    nombre = "Datos_Raw"
  }

  expect_failures = [var.nombre]
}
