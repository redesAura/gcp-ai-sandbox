locals {
  filtros_rai = ["HATE_SPEECH", "HARASSMENT", "SEXUALLY_EXPLICIT", "DANGEROUS"]

  dataset = "${replace(var.nombre, "-", "_")}_registro"

  retencion_ms = var.dias_retencion * 86400000
}

resource "google_model_armor_template" "plantilla" {
  template_id = var.nombre
  project     = var.proyecto
  location    = var.region
  labels      = var.etiquetas

  filter_config {
    pi_and_jailbreak_filter_settings {
      filter_enforcement = "ENABLED"
      confidence_level   = var.nivel_confianza
    }

    sdp_settings {
      basic_config {
        filter_enforcement = "ENABLED"
      }
    }

    rai_settings {
      dynamic "rai_filters" {
        for_each = local.filtros_rai
        content {
          filter_type      = rai_filters.value
          confidence_level = var.nivel_confianza
        }
      }
    }

    malicious_uri_filter_settings {
      filter_enforcement = "ENABLED"
    }
  }

  template_metadata {
    enforcement_type        = "INSPECT_AND_BLOCK"
    log_sanitize_operations = true
    log_template_operations = true

    multi_language_detection {
      enable_multi_language_detection = true
    }
  }
}

# Piso mínimo para todo proyecto bajo la carpeta: Vertex AI aplica estos filtros aunque la petición no pida plantilla
resource "google_model_armor_floorsetting" "piso" {
  parent                           = var.carpeta
  location                         = "global"
  enable_floor_setting_enforcement = true
  integrated_services              = ["AI_PLATFORM"]

  ai_platform_floor_setting {
    inspect_and_block    = true
    enable_cloud_logging = true
  }

  filter_config {
    pi_and_jailbreak_filter_settings {
      filter_enforcement = "ENABLED"
      confidence_level   = var.nivel_confianza
    }

    sdp_settings {
      basic_config {
        filter_enforcement = "ENABLED"
      }
    }

    rai_settings {
      dynamic "rai_filters" {
        for_each = local.filtros_rai
        content {
          filter_type      = rai_filters.value
          confidence_level = var.nivel_confianza
        }
      }
    }

    malicious_uri_filter_settings {
      filter_enforcement = "ENABLED"
    }
  }

  floor_setting_metadata {
    multi_language_detection {
      enable_multi_language_detection = true
    }
  }
}

# Sin tabla: con una referencia completa en output_uri, Vertex AI exige que la tabla no exista y la crea
resource "google_bigquery_dataset" "registro" {
  dataset_id                      = local.dataset
  project                         = var.proyecto
  location                        = var.region
  description                     = "Registro de peticiones y respuestas de los modelos"
  default_partition_expiration_ms = local.retencion_ms
  delete_contents_on_destroy      = false
  labels                          = var.etiquetas

  default_encryption_configuration {
    kms_key_name = var.llave_bigquery
  }
}

resource "google_bigquery_dataset_iam_member" "escritores" {
  for_each = toset(var.escritores_registro)

  project    = var.proyecto
  dataset_id = google_bigquery_dataset.registro.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = each.value
}

resource "google_bigquery_dataset_iam_member" "lectores" {
  for_each = toset(var.lectores_registro)

  project    = var.proyecto
  dataset_id = google_bigquery_dataset.registro.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = each.value
}
