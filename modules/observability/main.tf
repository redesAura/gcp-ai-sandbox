locals {
  agente_notificaciones = "serviceAccount:service-${var.numero_proyecto}@gcp-sa-monitoring-notification.iam.gserviceaccount.com"

  dataset_facturacion = regex("^projects/(?P<proyecto>[^/]+)/datasets/(?P<dataset>[^/]+)$", var.dataset_facturacion)
  topico              = regex("^projects/(?P<proyecto>[^/]+)/topics/(?P<nombre>[^/]+)$", var.topico_cost_guard)
  tabla_facturacion   = coalesce(var.tabla_facturacion, "gcp_billing_export_v1_${replace(var.billing_account, "-", "_")}")
}

resource "google_monitoring_dashboard" "plataforma" {
  project        = var.proyecto
  dashboard_json = templatefile("${path.module}/tablero.json", { nombre = "${var.nombre} - GPU, Vertex AI y tokens" })
}

resource "google_monitoring_notification_channel" "cost_guard" {
  project      = var.proyecto
  display_name = "${var.nombre} cost-guard"
  type         = "pubsub"
  description  = "Manda las alertas de GPU ociosa a la función de apagado de cost-guard"
  user_labels  = var.etiquetas

  labels = {
    topic = var.topico_cost_guard
  }
}

# Cloud Monitoring publica en el tópico con su agente de notificaciones
resource "google_pubsub_topic_iam_member" "notificaciones" {
  project = local.topico.proyecto
  topic   = local.topico.nombre
  role    = "roles/pubsub.publisher"
  member  = local.agente_notificaciones
}

resource "google_monitoring_alert_policy" "gpu_ociosa" {
  project               = var.proyecto
  display_name          = "${var.nombre} GPU ociosa ${var.minutos_inactividad} minutos"
  combiner              = "OR"
  severity              = "WARNING"
  notification_channels = concat([google_monitoring_notification_channel.cost_guard.id], var.canales_adicionales)
  user_labels           = var.etiquetas

  conditions {
    display_name = "Uso de GPU menor a ${var.umbral_gpu_ociosa} % durante ${var.minutos_inactividad} minutos"

    condition_threshold {
      filter          = "resource.type = \"gce_instance\" AND metric.type = \"agent.googleapis.com/gpu/utilization\""
      comparison      = "COMPARISON_LT"
      threshold_value = var.umbral_gpu_ociosa
      duration        = "${var.minutos_inactividad * 60}s"
      # Sin datos (VM apagada) no hay nada que apagar
      evaluation_missing_data = "EVALUATION_MISSING_DATA_INACTIVE"

      # Una VM está ociosa si ni su GPU más usada pasa el umbral
      aggregations {
        alignment_period     = "300s"
        per_series_aligner   = "ALIGN_MEAN"
        cross_series_reducer = "REDUCE_MAX"
        group_by_fields      = ["resource.label.project_id", "resource.label.zone", "resource.label.instance_id"]
      }

      trigger {
        count = 1
      }
    }
  }

  alert_strategy {
    auto_close = "1800s"
  }

  documentation {
    mime_type = "text/markdown"
    content   = "La VM tiene GPU sin uso desde hace ${var.minutos_inactividad} minutos. La función de cost-guard la detiene automáticamente."
  }

  depends_on = [google_pubsub_topic_iam_member.notificaciones]
}

resource "google_monitoring_custom_service" "plataforma" {
  project      = var.proyecto
  service_id   = "${var.nombre}-vertex-ai"
  display_name = "${var.nombre} Vertex AI compartido"
  user_labels  = var.etiquetas
}

# Disponibilidad de la API de Vertex AI vista desde el proyecto de plataforma: peticiones sin error 5xx
resource "google_monitoring_slo" "disponibilidad" {
  project         = var.proyecto
  service         = google_monitoring_custom_service.plataforma.service_id
  slo_id          = "disponibilidad-mensual"
  display_name    = "Vertex AI disponible ${format("%.1f", var.objetivo_slo * 100)} % al mes"
  goal            = var.objetivo_slo
  calendar_period = "MONTH"
  user_labels     = var.etiquetas

  request_based_sli {
    good_total_ratio {
      total_service_filter = join(" AND ", [
        "metric.type=\"serviceruntime.googleapis.com/api/request_count\"",
        "resource.type=\"consumed_api\"",
        "resource.label.\"service\"=\"aiplatform.googleapis.com\"",
      ])
      bad_service_filter = join(" AND ", [
        "metric.type=\"serviceruntime.googleapis.com/api/request_count\"",
        "resource.type=\"consumed_api\"",
        "resource.label.\"service\"=\"aiplatform.googleapis.com\"",
        "metric.label.\"response_code_class\"=\"5xx\"",
      ])
    }
  }
}

resource "google_bigquery_dataset" "costos" {
  dataset_id                 = replace("${var.nombre}_costos", "-", "_")
  project                    = var.proyecto
  location                   = var.region
  description                = "Vistas sobre la exportación de facturación para el tablero de costos"
  delete_contents_on_destroy = false
  labels                     = var.etiquetas

  default_encryption_configuration {
    kms_key_name = var.llave_bigquery
  }
}

# BigQuery rechaza una vista sobre una tabla que no existe, y la exportación de facturación solo
# existe después de activarla a mano y de que Google escriba la primera vez
resource "google_bigquery_table" "costos" {
  #checkov:skip=CKV_GCP_80:una vista no guarda datos; la tabla de origen y el dataset usan CMEK
  #checkov:skip=CKV_GCP_121:una vista no guarda datos que proteger contra borrado
  count = var.crear_vista_costos ? 1 : 0

  dataset_id          = google_bigquery_dataset.costos.dataset_id
  project             = var.proyecto
  table_id            = "costo_por_equipo"
  description         = "Costo mensual por equipo, servicio, SKU, acelerador y modelo"
  deletion_protection = false
  labels              = var.etiquetas

  view {
    query          = templatefile("${path.module}/costos.sql", { tabla = "${local.dataset_facturacion.proyecto}.${local.dataset_facturacion.dataset}.${local.tabla_facturacion}" })
    use_legacy_sql = false
  }
}
