locals {
  filtros_rai = ["HATE_SPEECH", "HARASSMENT", "SEXUALLY_EXPLICIT", "DANGEROUS"]

  # Google solo deja conectar el piso a Vertex AI en un proyecto, no en una carpeta ni en la organización
  es_proyecto = startswith(var.padre, "projects/")
}

resource "google_model_armor_floorsetting" "piso" {
  parent                           = var.padre
  location                         = "global"
  enable_floor_setting_enforcement = true
  integrated_services              = local.es_proyecto ? ["AI_PLATFORM"] : null

  dynamic "ai_platform_floor_setting" {
    for_each = local.es_proyecto ? [1] : []
    content {
      inspect_and_block    = true
      enable_cloud_logging = true
    }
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
