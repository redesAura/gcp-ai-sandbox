mock_provider "google" {
  mock_resource "google_vertex_ai_index_endpoint_deployed_index" {
    defaults = {
      private_endpoints = [{
        match_grpc_address      = ""
        psc_automated_endpoints = []
        service_attachment      = "projects/tenant-123/regions/us-central1/serviceAttachments/sa-indice-123"
      }]
    }
  }

  mock_resource "google_compute_address" {
    defaults = {
      id      = "projects/redesaura-aisbx-analitica/regions/us-central1/addresses/redesaura-aisbx-analitica-vs-psc"
      address = "10.20.0.60"
    }
  }
}

mock_provider "google-beta" {}

variables {
  proyecto = "redesaura-aisbx-analitica"
  nombre   = "redesaura-aisbx-analitica"
  red      = "projects/redesaura-net-hub/global/networks/vpc-spoke"
  subred   = "projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-aisbx-analitica"

  etiquetas = {
    team        = "analitica"
    owner       = "gcp-ai-analitica"
    cost_center = "cc-ia"
    expires     = "2027-03-31"
    managed_by  = "terraform"
  }
}

run "indice_streaming_tree_ah" {
  command = plan

  assert {
    condition     = google_vertex_ai_index.indice.index_update_method == "STREAM_UPDATE"
    error_message = "El índice debe aceptar actualizaciones en streaming para nacer vacío."
  }

  assert {
    condition     = google_vertex_ai_index.indice.metadata[0].config[0].dimensions == 768
    error_message = "Por defecto el índice usa 768 dimensiones, las de text-embedding-005."
  }

  assert {
    condition     = length(google_vertex_ai_index.indice.metadata[0].config[0].algorithm_config[0].tree_ah_config) == 1
    error_message = "El índice debe usar tree-AH."
  }

  assert {
    condition     = google_vertex_ai_index.indice.metadata[0].contents_delta_uri == null
    error_message = "El índice no necesita datos iniciales."
  }

  assert {
    condition     = google_vertex_ai_index.indice.metadata[0].config[0].feature_norm_type == "UNIT_L2_NORM"
    error_message = "Con producto punto los vectores se normalizan."
  }

  assert {
    condition     = google_vertex_ai_index.indice.labels["team"] == "analitica" && google_vertex_ai_index_endpoint.endpoint.labels["team"] == "analitica"
    error_message = "El índice y el endpoint deben llevar las etiquetas."
  }
}

run "endpoint_privado_por_psc" {
  command = plan

  assert {
    condition     = google_vertex_ai_index_endpoint.endpoint.private_service_connect_config[0].enable_private_service_connect
    error_message = "El index endpoint debe usar Private Service Connect."
  }

  assert {
    condition     = google_vertex_ai_index_endpoint.endpoint.public_endpoint_enabled == false && google_vertex_ai_index_endpoint.endpoint.network == null
    error_message = "El index endpoint no debe ser público ni usar peering."
  }

  assert {
    condition     = google_vertex_ai_index_endpoint.endpoint.private_service_connect_config[0].project_allowlist == tolist(["redesaura-aisbx-analitica"])
    error_message = "Por defecto solo el proyecto del sandbox puede conectarse."
  }
}

run "despliegue_pequeno" {
  command = plan

  assert {
    condition = (
      google_vertex_ai_index_endpoint_deployed_index.desplegado.dedicated_resources[0].min_replica_count == 1 &&
      google_vertex_ai_index_endpoint_deployed_index.desplegado.dedicated_resources[0].max_replica_count == 2 &&
      google_vertex_ai_index_endpoint_deployed_index.desplegado.dedicated_resources[0].machine_spec[0].machine_type == "e2-standard-2"
    )
    error_message = "El índice se despliega con una réplica mínima en e2-standard-2."
  }

  assert {
    condition     = google_vertex_ai_index_endpoint_deployed_index.desplegado.deployed_index_id == "redesaura_aisbx_analitica"
    error_message = "El ID del índice desplegado solo admite letras, números y guiones bajos."
  }
}

run "consumidor_psc_en_la_subred" {
  command = apply

  assert {
    condition     = google_compute_address.psc.address_type == "INTERNAL" && google_compute_address.psc.subnetwork == var.subred
    error_message = "La IP de PSC debe ser interna y estar en la subred del equipo."
  }

  assert {
    condition     = google_compute_forwarding_rule.psc.target == "projects/tenant-123/regions/us-central1/serviceAttachments/sa-indice-123"
    error_message = "La regla de reenvío debe apuntar al service attachment del índice desplegado."
  }

  assert {
    condition     = output.ip_psc == "10.20.0.60"
    error_message = "La salida debe ser la IP interna de PSC."
  }
}

run "distancia_desconocida_falla" {
  command = plan

  variables {
    distancia = "COSINE"
  }

  expect_failures = [var.distancia]
}

run "maquina_no_admitida_falla" {
  command = plan

  variables {
    tipo_maquina = "g2-standard-8"
  }

  expect_failures = [var.tipo_maquina]
}

run "replicas_cero_falla" {
  command = plan

  variables {
    replicas_max = 0
  }

  expect_failures = [var.replicas_max]
}
