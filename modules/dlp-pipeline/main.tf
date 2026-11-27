locals {
  padre = "projects/${var.proyecto}/locations/${var.region}"

  # Tipos de archivo que la acción deidentify sabe transformar
  tipos_archivo = ["TEXT_FILE", "CSV", "TSV"]

  agente_dlp = "service-${data.google_project.proyecto.number}@dlp-api.iam.gserviceaccount.com"
}

data "google_project" "proyecto" {
  project_id = var.proyecto
}

resource "google_data_loss_prevention_inspect_template" "datos_personales" {
  parent       = local.padre
  template_id  = "datos-personales"
  display_name = "Datos personales"
  description  = "infoTypes que se buscan antes de pasar datos a curated"

  inspect_config {
    min_likelihood = "POSSIBLE"

    dynamic "info_types" {
      for_each = var.tipos_info
      content {
        name = info_types.value
      }
    }
  }
}

resource "google_data_loss_prevention_deidentify_template" "reemplazo" {
  parent       = local.padre
  template_id  = "reemplazo-por-infotype"
  display_name = "Reemplazo por infoType"
  description  = "Cambia cada hallazgo por el nombre de su infoType, en texto libre y en CSV o TSV"

  deidentify_config {
    info_type_transformations {
      # Sin info_types aplica a todo lo que encuentre la plantilla de inspección
      transformations {
        primitive_transformation {
          replace_with_info_type_config = true
        }
      }
    }
  }
}

resource "google_bigquery_dataset" "hallazgos" {
  dataset_id                 = var.dataset_hallazgos
  project                    = var.proyecto
  location                   = var.region
  description                = "Hallazgos de Sensitive Data Protection en raw y curated"
  delete_contents_on_destroy = false
  labels                     = var.etiquetas

  default_encryption_configuration {
    kms_key_name = var.llave_bigquery
  }
}

resource "google_bigquery_dataset_iam_member" "agente_dlp" {
  project    = var.proyecto
  dataset_id = google_bigquery_dataset.hallazgos.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:${local.agente_dlp}"
}

resource "google_data_loss_prevention_job_trigger" "anonimizar_raw" {
  parent       = local.padre
  trigger_id   = "anonimizar-raw"
  display_name = "Anonimizar raw hacia curated"
  description  = "Inspecciona los archivos nuevos de raw y escribe la copia enmascarada en curated"

  triggers {
    schedule {
      recurrence_period_duration = var.horario
    }
  }

  inspect_job {
    inspect_template_name = google_data_loss_prevention_inspect_template.datos_personales.id

    storage_config {
      cloud_storage_options {
        file_types = local.tipos_archivo
        file_set {
          url = "gs://${var.bucket_raw}/**"
        }
      }

      # Cada corrida solo toma lo que cambió desde la anterior
      timespan_config {
        enable_auto_population_of_timespan_config = true
      }
    }

    actions {
      deidentify {
        cloud_storage_output    = "gs://${var.bucket_curated}/"
        file_types_to_transform = local.tipos_archivo

        transformation_config {
          deidentify_template = google_data_loss_prevention_deidentify_template.reemplazo.id
        }

        transformation_details_storage_config {
          table {
            project_id = var.proyecto
            dataset_id = google_bigquery_dataset.hallazgos.dataset_id
            table_id   = "transformaciones_raw"
          }
        }
      }
    }

    actions {
      save_findings {
        output_config {
          table {
            project_id = var.proyecto
            dataset_id = google_bigquery_dataset.hallazgos.dataset_id
            table_id   = "hallazgos_raw"
          }
        }
      }
    }
  }

  depends_on = [google_bigquery_dataset_iam_member.agente_dlp]
}

resource "google_data_loss_prevention_job_trigger" "verificar_curated" {
  parent       = local.padre
  trigger_id   = "verificar-curated"
  display_name = "Verificar curated"
  description  = "Inspecciona curated; cualquier hallazgo es un dato personal que no se enmascaró"

  triggers {
    schedule {
      recurrence_period_duration = var.horario
    }
  }

  inspect_job {
    inspect_template_name = google_data_loss_prevention_inspect_template.datos_personales.id

    storage_config {
      cloud_storage_options {
        file_set {
          url = "gs://${var.bucket_curated}/**"
        }
      }

      timespan_config {
        enable_auto_population_of_timespan_config = true
      }
    }

    actions {
      save_findings {
        output_config {
          table {
            project_id = var.proyecto
            dataset_id = google_bigquery_dataset.hallazgos.dataset_id
            table_id   = "hallazgos_curated"
          }
        }
      }
    }

    actions {
      publish_summary_to_cscc {}
    }
  }

  depends_on = [google_bigquery_dataset_iam_member.agente_dlp]
}
