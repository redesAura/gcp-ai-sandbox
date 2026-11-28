resource "google_vertex_ai_index" "indice" {
  display_name        = "${var.nombre}-indice"
  description         = "Índice de Vector Search de ${var.nombre}"
  project             = var.proyecto
  region              = var.region
  index_update_method = "STREAM_UPDATE"
  labels              = var.etiquetas

  # Con STREAM_UPDATE el índice nace vacío y se llena con upsertDatapoints
  metadata {
    config {
      dimensions                  = var.dimensiones
      approximate_neighbors_count = 150
      distance_measure_type       = var.distancia
      feature_norm_type           = var.distancia == "DOT_PRODUCT_DISTANCE" ? "UNIT_L2_NORM" : "NONE"
      shard_size                  = "SHARD_SIZE_SMALL"

      algorithm_config {
        tree_ah_config {
          leaf_node_embedding_count    = 500
          leaf_nodes_to_search_percent = 7
        }
      }
    }
  }
}

resource "google_vertex_ai_index_endpoint" "endpoint" {
  display_name            = "${var.nombre}-endpoint"
  description             = "Endpoint privado por Private Service Connect de ${var.nombre}"
  project                 = var.proyecto
  region                  = var.region
  public_endpoint_enabled = false
  labels                  = var.etiquetas

  private_service_connect_config {
    enable_private_service_connect = true
    project_allowlist              = distinct(concat([var.proyecto], var.proyectos_permitidos))
  }
}

resource "google_vertex_ai_index_endpoint_deployed_index" "desplegado" {
  deployed_index_id = replace(var.nombre, "-", "_")
  display_name      = "${var.nombre}-desplegado"
  index_endpoint    = google_vertex_ai_index_endpoint.endpoint.id
  index             = google_vertex_ai_index.indice.id
  region            = var.region

  dedicated_resources {
    min_replica_count = 1
    max_replica_count = var.replicas_max

    machine_spec {
      machine_type = var.tipo_maquina
    }
  }
}

resource "google_compute_address" "psc" {
  name         = "${var.nombre}-vs-psc"
  project      = var.proyecto
  region       = var.region
  address_type = "INTERNAL"
  subnetwork   = var.subred
  labels       = var.etiquetas
}

resource "google_compute_forwarding_rule" "psc" {
  name                  = "${var.nombre}-vs-psc"
  project               = var.proyecto
  region                = var.region
  network               = var.red
  ip_address            = google_compute_address.psc.id
  target                = google_vertex_ai_index_endpoint_deployed_index.desplegado.private_endpoints[0].service_attachment
  load_balancing_scheme = ""
  labels                = var.etiquetas
}
