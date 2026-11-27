mock_provider "google" {
  mock_resource "google_compute_address" {
    defaults = {
      id      = "projects/redesaura-aisbx-analitica/regions/us-central1/addresses/redesaura-aisbx-analitica-endpoint-psc"
      address = "10.20.0.50"
    }
  }
}

mock_provider "google-beta" {}

variables {
  proyecto         = "redesaura-aisbx-analitica"
  nombre           = "redesaura-aisbx-analitica-endpoint"
  llave_aiplatform = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/aiplatform"
  tabla_registro   = "bq://redesaura-ai-platform.registro_peticiones.aisbx_analitica"

  etiquetas = {
    team        = "analitica"
    owner       = "gcp-ai-analitica"
    cost_center = "cc-ia"
    expires     = "2027-03-31"
    managed_by  = "terraform"
  }
}

run "privado_por_psc_y_con_cmek" {
  command = plan

  assert {
    condition     = google_vertex_ai_endpoint.endpoint.private_service_connect_config[0].enable_private_service_connect
    error_message = "El endpoint debe usar Private Service Connect."
  }

  assert {
    condition     = google_vertex_ai_endpoint.endpoint.network == null && google_vertex_ai_endpoint.endpoint.dedicated_endpoint_enabled == null
    error_message = "El endpoint no debe tener peering ni endpoint público dedicado."
  }

  assert {
    condition     = google_vertex_ai_endpoint.endpoint.private_service_connect_config[0].project_allowlist == tolist(["redesaura-aisbx-analitica"])
    error_message = "Por defecto solo el proyecto del sandbox puede conectarse."
  }

  assert {
    condition     = google_vertex_ai_endpoint.endpoint.encryption_spec[0].kms_key_name == var.llave_aiplatform
    error_message = "El endpoint debe usar la llave de aiplatform."
  }

  assert {
    condition     = can(regex("^[1-9][0-9]{0,9}$", google_vertex_ai_endpoint.endpoint.name))
    error_message = "El ID calculado debe ser numérico y de hasta 10 dígitos."
  }

  assert {
    condition     = google_vertex_ai_endpoint.endpoint.labels["team"] == "analitica"
    error_message = "El endpoint debe llevar las etiquetas."
  }
}

run "registro_en_bigquery" {
  command = plan

  assert {
    condition     = google_vertex_ai_endpoint.endpoint.predict_request_response_logging_config[0].enabled
    error_message = "El registro de peticiones y respuestas debe estar activo."
  }

  assert {
    condition     = google_vertex_ai_endpoint.endpoint.predict_request_response_logging_config[0].sampling_rate == 1
    error_message = "Por defecto se registran todas las peticiones."
  }

  assert {
    condition     = google_vertex_ai_endpoint.endpoint.predict_request_response_logging_config[0].bigquery_destination[0].output_uri == var.tabla_registro
    error_message = "El registro debe ir a la tabla indicada."
  }
}

run "sin_adjunto_no_hay_consumidor" {
  command = plan

  assert {
    condition     = length(google_compute_forwarding_rule.psc) == 0 && length(google_compute_address.psc) == 0
    error_message = "Sin service attachment no se crea el endpoint de PSC."
  }

  assert {
    condition     = output.ip_psc == null
    error_message = "Sin endpoint de PSC no hay IP."
  }
}

run "con_adjunto_crea_el_endpoint_psc" {
  command = apply

  variables {
    proyectos_permitidos = ["redesaura-ai-platform"]
    adjunto_servicio     = "projects/tenant-123/regions/us-central1/serviceAttachments/sa-endpoint-123"
    red                  = "projects/redesaura-net-hub/global/networks/vpc-spoke"
    subred               = "projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-aisbx-analitica"
  }

  assert {
    condition     = google_compute_address.psc[0].address_type == "INTERNAL" && google_compute_address.psc[0].subnetwork == var.subred
    error_message = "La IP de PSC debe ser interna y estar en la subred del equipo."
  }

  assert {
    condition     = google_compute_forwarding_rule.psc[0].target == var.adjunto_servicio && google_compute_forwarding_rule.psc[0].load_balancing_scheme == ""
    error_message = "La regla de reenvío debe apuntar al service attachment del endpoint."
  }

  assert {
    condition     = output.ip_psc == "10.20.0.50"
    error_message = "La salida debe ser la IP interna de PSC."
  }

  assert {
    condition     = google_vertex_ai_endpoint.endpoint.private_service_connect_config[0].project_allowlist == tolist(["redesaura-aisbx-analitica", "redesaura-ai-platform"])
    error_message = "Los proyectos extra se suman a la lista de PSC."
  }
}

run "adjunto_sin_subred_falla" {
  command = plan

  variables {
    adjunto_servicio = "projects/tenant-123/regions/us-central1/serviceAttachments/sa-endpoint-123"
  }

  expect_failures = [google_compute_address.psc]
}

run "tabla_sin_formato_bq_falla" {
  command = plan

  variables {
    tabla_registro = "redesaura-ai-platform.registro_peticiones.aisbx_analitica"
  }

  expect_failures = [var.tabla_registro]
}

run "tabla_sin_nombre_de_tabla_falla" {
  command = plan

  variables {
    tabla_registro = "bq://redesaura-ai-platform.registro_peticiones"
  }

  expect_failures = [var.tabla_registro]
}

run "muestreo_cero_falla" {
  command = plan

  variables {
    tasa_muestreo = 0
  }

  expect_failures = [var.tasa_muestreo]
}

run "muestreo_mayor_a_uno_falla" {
  command = plan

  variables {
    tasa_muestreo = 1.5
  }

  expect_failures = [var.tasa_muestreo]
}

run "id_con_cero_inicial_falla" {
  command = plan

  variables {
    id_endpoint = "0123"
  }

  expect_failures = [var.id_endpoint]
}
