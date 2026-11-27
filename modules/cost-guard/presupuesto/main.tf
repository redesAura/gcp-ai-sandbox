resource "google_billing_budget" "sandbox" {
  billing_account = var.billing_account
  display_name    = coalesce(var.nombre_visible, "presupuesto ${var.proyecto}")

  budget_filter {
    projects               = ["projects/${var.numero_proyecto}"]
    calendar_period        = "MONTH"
    credit_types_treatment = "INCLUDE_ALL_CREDITS"
  }

  # null usa la moneda de la cuenta de facturación; otra distinta la rechaza la API
  amount {
    specified_amount {
      currency_code = var.moneda
      units         = tostring(var.monto_usd)
    }
  }

  dynamic "threshold_rules" {
    for_each = var.umbrales
    content {
      threshold_percent = threshold_rules.value
      spend_basis       = "CURRENT_SPEND"
    }
  }

  # Además del tópico, los administradores de facturación reciben correo en cada umbral
  all_updates_rule {
    pubsub_topic                     = var.topico
    schema_version                   = "1.0"
    monitoring_notification_channels = var.canales_notificacion
    disable_default_iam_recipients   = false
  }
}
