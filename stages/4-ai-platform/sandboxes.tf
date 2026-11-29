# Lo mínimo para que 5-sandboxes conecte cada sandbox a la plataforma compartida, recurso por recurso.
# Cada permiso de IAM lleva una condición que solo deja dar el rol que necesita el sandbox
locals {
  con_sandboxes = var.cuenta_sandboxes != null

  # Rol personalizado => proyecto, permisos y único rol que deja dar
  concesores_sandboxes = {
    topico = {
      proyecto  = "ai-platform"
      role_id   = "concesorTopicoCostGuard"
      titulo    = "Conectar presupuestos al tópico de cost-guard"
      permisos  = ["pubsub.topics.get", "pubsub.topics.getIamPolicy", "pubsub.topics.setIamPolicy"]
      delegable = "roles/pubsub.publisher"
    }
    curated = {
      proyecto  = local.clave_datos
      role_id   = "concesorCurated"
      titulo    = "Dar lectura del bucket curated"
      permisos  = ["storage.buckets.get", "storage.buckets.getIamPolicy", "storage.buckets.setIamPolicy"]
      delegable = "roles/storage.objectViewer"
    }
    repositorios = {
      proyecto  = "ai-platform"
      role_id   = "concesorRepositorios"
      titulo    = "Dar lectura de los repositorios compartidos"
      permisos  = ["artifactregistry.repositories.get", "artifactregistry.repositories.getIamPolicy", "artifactregistry.repositories.setIamPolicy"]
      delegable = "roles/artifactregistry.reader"
    }
  }

  # Solo el bucket acepta la condición; tópicos y repositorios la rechazan
  condicion_sandboxes = { for k, c in local.concesores_sandboxes : k => "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['${c.delegable}'])" }
}

resource "google_project_iam_custom_role" "concesor_sandboxes" {
  for_each = local.con_sandboxes ? local.concesores_sandboxes : {}

  project     = module.proyecto[each.value.proyecto].project_id
  role_id     = each.value.role_id
  title       = each.value.titulo
  description = "5-sandboxes solo puede dar ${each.value.delegable} con este rol"
  permissions = each.value.permisos
}

# Cloud Billing publica los avisos del presupuesto de cada sandbox con su propia cuenta.
# Los tópicos de Pub/Sub no aceptan condiciones de IAM ("Can't set conditional policy on this
# resource"), así que aquí el límite es el rol personalizado, que solo cubre este tópico
resource "google_pubsub_topic_iam_member" "sandboxes_cost_guard" {
  count = local.con_sandboxes ? 1 : 0

  project = module.proyecto["ai-platform"].project_id
  topic   = module.cost_guard.topico
  role    = google_project_iam_custom_role.concesor_sandboxes["topico"].name
  member  = "serviceAccount:${var.cuenta_sandboxes}"
}

# Para dar a cada equipo lectura de sus rutas de curated
resource "google_storage_bucket_iam_member" "sandboxes_curated" {
  count = local.con_sandboxes ? 1 : 0

  bucket = module.lago_datos.buckets["curated"]
  role   = google_project_iam_custom_role.concesor_sandboxes["curated"].name
  member = "serviceAccount:${var.cuenta_sandboxes}"

  condition {
    title      = "solo-object-viewer"
    expression = local.condicion_sandboxes["curated"]
  }
}

# Para dar lectura de las imágenes y plantillas de pipelines a cada sandbox. Los repositorios
# tampoco aceptan condiciones de IAM: el límite es el rol personalizado sobre estos dos repositorios
resource "google_artifact_registry_repository_iam_member" "sandboxes" {
  for_each = local.con_sandboxes ? toset(["docker", "kfp"]) : toset([])

  project    = module.proyecto["ai-platform"].project_id
  location   = var.region
  repository = module.mlops.repositorios[each.key]
  role       = google_project_iam_custom_role.concesor_sandboxes["repositorios"].name
  member     = "serviceAccount:${var.cuenta_sandboxes}"
}

# Cloud Run comprueba que quien despliega el agente de un sandbox pueda descargar su imagen del
# repositorio compartido; leer imágenes no le da nada más
resource "google_artifact_registry_repository_iam_member" "sandboxes_lectura_docker" {
  count = local.con_sandboxes ? 1 : 0

  project    = module.proyecto["ai-platform"].project_id
  location   = var.region
  repository = module.mlops.repositorios["docker"]
  role       = "roles/artifactregistry.reader"
  member     = "serviceAccount:${var.cuenta_sandboxes}"
}

# Para agregar cada sandbox al alcance de métricas del tablero y la alerta de GPU ociosa
resource "google_project_iam_member" "sandboxes_metricas" {
  count = local.con_sandboxes ? 1 : 0

  project = module.proyecto["ai-platform"].project_id
  role    = "roles/monitoring.metricsScopesAdmin"
  member  = "serviceAccount:${var.cuenta_sandboxes}"
}

# Los ingenieros de ML de cada equipo ven el clúster de GKE compartido
resource "google_project_iam_member" "sandboxes_gke" {
  count = local.con_sandboxes ? 1 : 0

  project = module.proyecto["ai-platform"].project_id
  role    = "roles/resourcemanager.projectIamAdmin"
  member  = "serviceAccount:${var.cuenta_sandboxes}"

  condition {
    title      = "solo-cluster-viewer"
    expression = "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/container.clusterViewer'])"
  }
}
