# Lo mínimo para que 5-sandboxes conecte cada sandbox a la plataforma compartida, recurso por recurso
locals {
  con_sandboxes = var.cuenta_sandboxes != null
}

# Para que Cloud Billing publique los avisos del presupuesto de cada sandbox
resource "google_pubsub_topic_iam_member" "sandboxes_cost_guard" {
  count = local.con_sandboxes ? 1 : 0

  project = module.proyecto["ai-platform"].project_id
  topic   = module.cost_guard.topico
  role    = "roles/pubsub.admin"
  member  = "serviceAccount:${var.cuenta_sandboxes}"
}

# Para agregar cada sandbox al alcance de métricas del tablero y la alerta de GPU ociosa
resource "google_project_iam_member" "sandboxes_metricas" {
  count = local.con_sandboxes ? 1 : 0

  project = module.proyecto["ai-platform"].project_id
  role    = "roles/monitoring.metricsScopesAdmin"
  member  = "serviceAccount:${var.cuenta_sandboxes}"
}

# Para dar a cada equipo lectura de sus rutas y tablas de curated
resource "google_storage_bucket_iam_member" "sandboxes_curated" {
  count = local.con_sandboxes ? 1 : 0

  bucket = module.lago_datos.buckets["curated"]
  role   = "roles/storage.admin"
  member = "serviceAccount:${var.cuenta_sandboxes}"
}

resource "google_bigquery_dataset_iam_member" "sandboxes_curated" {
  count = local.con_sandboxes ? 1 : 0

  project    = module.proyecto["ai-data"].project_id
  dataset_id = module.lago_datos.datasets["curated"]
  role       = "roles/bigquery.dataOwner"
  member     = "serviceAccount:${var.cuenta_sandboxes}"
}

# Para que el agente de Vertex AI de cada sandbox escriba en el registro de peticiones
resource "google_bigquery_dataset_iam_member" "sandboxes_registro" {
  count = local.con_sandboxes ? 1 : 0

  project    = module.proyecto["ai-platform"].project_id
  dataset_id = module.guardrails.dataset_registro
  role       = "roles/bigquery.dataOwner"
  member     = "serviceAccount:${var.cuenta_sandboxes}"
}

# Para dar lectura de las imágenes y plantillas de pipelines a cada sandbox
resource "google_artifact_registry_repository_iam_member" "sandboxes" {
  for_each = local.con_sandboxes ? toset(["docker", "kfp"]) : toset([])

  project    = module.proyecto["ai-platform"].project_id
  location   = var.region
  repository = module.mlops.repositorios[each.key]
  role       = "roles/artifactregistry.admin"
  member     = "serviceAccount:${var.cuenta_sandboxes}"
}
