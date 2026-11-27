mock_provider "google" {
  mock_resource "google_monitoring_notification_channel" {
    defaults = {
      id = "projects/redesaura-ai-platform/notificationChannels/111"
    }
  }
}

mock_provider "google-beta" {}

variables {
  proyecto            = "redesaura-ai-platform"
  numero_proyecto     = "123456789012"
  nombre              = "redesaura-plataforma"
  topico_cost_guard   = "projects/redesaura-ai-platform/topics/redesaura-cost-guard-avisos"
  dataset_facturacion = "projects/redesaura-logging/datasets/facturacion"
  billing_account     = "ABCDEF-012345-6789AB"
  llave_bigquery      = "projects/redesaura-security/locations/us-central1/keyRings/ai-sandbox/cryptoKeys/bigquery"

  etiquetas = {
    team        = "plataforma"
    owner       = "equipo-plataforma"
    cost_center = "cc-ia"
    expires     = "never"
    managed_by  = "terraform"
  }
}

run "alerta_gpu_ociosa_60_minutos_al_topico" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = google_monitoring_alert_policy.gpu_ociosa.conditions[0].condition_threshold[0].duration == "3600s"
    error_message = "La GPU debe estar ociosa 60 minutos antes de alertar."
  }

  assert {
    condition = (
      google_monitoring_alert_policy.gpu_ociosa.conditions[0].condition_threshold[0].comparison == "COMPARISON_LT" &&
      google_monitoring_alert_policy.gpu_ociosa.conditions[0].condition_threshold[0].threshold_value == 5
    )
    error_message = "La alerta se dispara con uso de GPU por debajo del umbral."
  }

  assert {
    condition     = contains(google_monitoring_alert_policy.gpu_ociosa.conditions[0].condition_threshold[0].aggregations[0].group_by_fields, "resource.label.instance_id")
    error_message = "La alerta debe identificar la instancia para que la función la detenga."
  }

  assert {
    condition     = tolist(google_monitoring_alert_policy.gpu_ociosa.notification_channels) == tolist(["projects/redesaura-ai-platform/notificationChannels/111"])
    error_message = "La alerta notifica al canal de Pub/Sub de cost-guard."
  }

  assert {
    condition = (
      google_monitoring_notification_channel.cost_guard.type == "pubsub" &&
      google_monitoring_notification_channel.cost_guard.labels["topic"] == "projects/redesaura-ai-platform/topics/redesaura-cost-guard-avisos"
    )
    error_message = "El canal debe publicar en el tópico de cost-guard."
  }

  assert {
    condition = (
      google_pubsub_topic_iam_member.notificaciones.topic == "redesaura-cost-guard-avisos" &&
      google_pubsub_topic_iam_member.notificaciones.role == "roles/pubsub.publisher" &&
      google_pubsub_topic_iam_member.notificaciones.member == "serviceAccount:service-123456789012@gcp-sa-monitoring-notification.iam.gserviceaccount.com"
    )
    error_message = "El agente de notificaciones de Cloud Monitoring debe poder publicar en el tópico."
  }
}

run "minutos_de_inactividad_configurables" {
  command = plan

  variables {
    minutos_inactividad = 90
    canales_adicionales = ["projects/redesaura-ai-platform/notificationChannels/222"]
  }

  assert {
    condition     = google_monitoring_alert_policy.gpu_ociosa.conditions[0].condition_threshold[0].duration == "5400s"
    error_message = "La duración debe salir de minutos_inactividad."
  }

  assert {
    condition     = contains(google_monitoring_alert_policy.gpu_ociosa.notification_channels, "projects/redesaura-ai-platform/notificationChannels/222")
    error_message = "Los canales adicionales también reciben la alerta."
  }
}

run "slo_mensual_995" {
  command = plan

  assert {
    condition     = google_monitoring_slo.disponibilidad.goal == 0.995 && google_monitoring_slo.disponibilidad.calendar_period == "MONTH"
    error_message = "El SLO de la plataforma debe ser 99.5 % mensual."
  }

  assert {
    condition     = google_monitoring_slo.disponibilidad.display_name == "Vertex AI disponible 99.5 % al mes"
    error_message = "El nombre del SLO debe mostrar el objetivo."
  }

  assert {
    condition     = strcontains(google_monitoring_slo.disponibilidad.request_based_sli[0].good_total_ratio[0].bad_service_filter, "response_code_class\"=\"5xx\"")
    error_message = "Las peticiones malas son las respuestas 5xx."
  }

  assert {
    condition     = strcontains(google_monitoring_slo.disponibilidad.request_based_sli[0].good_total_ratio[0].total_service_filter, "aiplatform.googleapis.com")
    error_message = "El SLO mide la API de Vertex AI."
  }
}

run "tablero_con_gpu_vertex_y_tokens" {
  command = plan

  assert {
    condition = alltrue([for m in [
      "agent.googleapis.com/gpu/utilization",
      "kubernetes.io/container/accelerator/duty_cycle",
      "aiplatform.googleapis.com/prediction/online/prediction_count",
      "aiplatform.googleapis.com/publisher/online_serving/token_count",
      "compute.googleapis.com/instance/uptime",
    ] : strcontains(google_monitoring_dashboard.plataforma.dashboard_json, m)])
    error_message = "El tablero debe mostrar uso de GPU, predicciones, tokens y VM encendidas."
  }

  assert {
    condition     = jsondecode(google_monitoring_dashboard.plataforma.dashboard_json).displayName == "redesaura-plataforma - GPU, Vertex AI y tokens"
    error_message = "El tablero debe ser JSON válido con su nombre."
  }
}

run "sin_exportacion_no_hay_vista" {
  command = plan

  assert {
    condition     = length(google_bigquery_table.costos) == 0 && output.vista_costos == null
    error_message = "La vista de costos no se debe crear hasta que exista la tabla de la exportación."
  }

  assert {
    condition     = google_bigquery_dataset.costos.default_encryption_configuration[0].kms_key_name == var.llave_bigquery
    error_message = "El dataset de costos se crea desde el principio, con CMEK."
  }
}

run "vista_de_costos_sobre_la_exportacion" {
  command = plan

  variables {
    crear_vista_costos = true
  }

  assert {
    condition     = strcontains(google_bigquery_table.costos[0].view[0].query, "`redesaura-logging.facturacion.gcp_billing_export_v1_ABCDEF_012345_6789AB`")
    error_message = "La vista debe leer la tabla que crea la exportación de facturación."
  }

  assert {
    condition     = google_bigquery_table.costos[0].view[0].use_legacy_sql == false
    error_message = "La vista usa SQL estándar."
  }

  assert {
    condition     = alltrue([for c in ["AS equipo", "AS servicio", "AS acelerador", "AS modelo", "AS costo_neto"] : strcontains(google_bigquery_table.costos[0].view[0].query, c)])
    error_message = "La vista agrupa por equipo, servicio, acelerador y modelo."
  }

  assert {
    condition     = google_bigquery_dataset.costos.default_encryption_configuration[0].kms_key_name == var.llave_bigquery && google_bigquery_dataset.costos.dataset_id == "redesaura_plataforma_costos"
    error_message = "El dataset de costos debe usar CMEK."
  }
}

run "tabla_de_facturacion_propia" {
  command = plan

  variables {
    crear_vista_costos = true
    tabla_facturacion  = "gcp_billing_export_resource_v1_ABCDEF_012345_6789AB"
  }

  assert {
    condition     = strcontains(google_bigquery_table.costos[0].view[0].query, "facturacion.gcp_billing_export_resource_v1_ABCDEF_012345_6789AB`")
    error_message = "Se debe poder usar otra tabla de exportación."
  }
}

run "topico_invalido_falla" {
  command = plan

  variables {
    topico_cost_guard = "avisos"
  }

  expect_failures = [var.topico_cost_guard]
}

run "objetivo_slo_invalido_falla" {
  command = plan

  variables {
    objetivo_slo = 1
  }

  expect_failures = [var.objetivo_slo]
}

run "dataset_invalido_falla" {
  command = plan

  variables {
    dataset_facturacion = "facturacion"
  }

  expect_failures = [var.dataset_facturacion]
}
