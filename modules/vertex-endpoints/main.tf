locals {
  # El ID de un endpoint debe ser numérico, sin ceros a la izquierda y de hasta 10 dígitos
  id_endpoint = coalesce(var.id_endpoint, tostring(parseint(substr(sha256("${var.proyecto}/${var.region}/${var.nombre}"), 0, 8), 16)))

  con_consumidor = var.adjunto_servicio != null
}

resource "google_vertex_ai_endpoint" "endpoint" {
  #checkov:skip=CKV2_GCP_33:El endpoint es privado por Private Service Connect (private_service_connect_config), no por peering
  name         = local.id_endpoint
  display_name = var.nombre
  description  = "Endpoint privado por Private Service Connect de ${var.nombre}"
  project      = var.proyecto
  location     = var.region
  region       = var.region
  labels       = var.etiquetas

  encryption_spec {
    kms_key_name = var.llave_aiplatform
  }

  private_service_connect_config {
    enable_private_service_connect = true
    project_allowlist              = distinct(concat([var.proyecto], var.proyectos_permitidos))
  }

  predict_request_response_logging_config {
    enabled       = true
    sampling_rate = var.tasa_muestreo

    bigquery_destination {
      output_uri = var.tabla_registro
    }
  }
}

resource "google_compute_address" "psc" {
  count = local.con_consumidor ? 1 : 0

  name         = "${var.nombre}-psc"
  project      = var.proyecto
  region       = var.region
  address_type = "INTERNAL"
  subnetwork   = var.subred
  labels       = var.etiquetas

  lifecycle {
    precondition {
      condition     = var.subred != null && var.red != null
      error_message = "Con adjunto_servicio hay que pasar red y subred."
    }
  }
}

resource "google_compute_forwarding_rule" "psc" {
  count = local.con_consumidor ? 1 : 0

  name                  = "${var.nombre}-psc"
  project               = var.proyecto
  region                = var.region
  network               = var.red
  ip_address            = google_compute_address.psc[0].id
  target                = var.adjunto_servicio
  load_balancing_scheme = ""
  labels                = var.etiquetas
}
