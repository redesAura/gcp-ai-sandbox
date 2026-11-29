locals {
  # Storage y BigQuery no usan google_project_service_identity; sus agentes salen de data sources
  identidades_beta = toset([for s in var.identidades : s if !contains(["storage.googleapis.com", "bigquery.googleapis.com"], s)])

  con_storage   = contains(var.apis, "storage.googleapis.com")
  con_bigquery  = contains(var.apis, "bigquery.googleapis.com")
  con_gke       = contains(var.apis, "container.googleapis.com")
  con_notebooks = contains(var.apis, "notebooks.googleapis.com")
  con_tpu       = contains(var.apis, "tpu.googleapis.com")
  con_host      = var.proyecto_host != null

  cuenta_apis_google = "serviceAccount:${google_project.proyecto.number}@cloudservices.gserviceaccount.com"
  agente_gke         = "serviceAccount:service-${google_project.proyecto.number}@container-engine-robot.iam.gserviceaccount.com"
  agente_notebooks   = "serviceAccount:service-${google_project.proyecto.number}@gcp-sa-notebooks.iam.gserviceaccount.com"
  agente_tpu         = "serviceAccount:service-${google_project.proyecto.number}@cloud-tpu.iam.gserviceaccount.com"

  subredes = { for nombre, s in var.subredes : nombre => regex("projects/[^/]+/regions/[^/]+/subnetworks/[^/]+$", s) }

  usuarios_red = merge(
    { for nombre, s in local.subredes : "${nombre}/apis" => { subred = s, miembro = local.cuenta_apis_google } },
    local.con_gke ? { for nombre, s in local.subredes : "${nombre}/gke" => { subred = s, miembro = local.agente_gke } } : {},
    local.con_notebooks ? { for nombre, s in local.subredes : "${nombre}/notebooks" => { subred = s, miembro = local.agente_notebooks } } : {},
    local.con_tpu ? { for nombre, s in local.subredes : "${nombre}/tpu" => { subred = s, miembro = local.agente_tpu } } : {},
  )
}

resource "google_project" "proyecto" {
  #checkov:skip=CKV2_GCP_5:La auditoría de todos los servicios se configura a nivel organización en 1-org (google_organization_iam_audit_config)
  name                = coalesce(var.nombre, var.project_id)
  project_id          = var.project_id
  folder_id           = var.carpeta
  billing_account     = var.billing_account
  labels              = var.etiquetas
  auto_create_network = false
  deletion_policy     = var.politica_borrado
}

resource "google_project_service" "api" {
  for_each = toset(var.apis)

  project            = google_project.proyecto.project_id
  service            = each.value
  disable_on_destroy = false
}

resource "google_project_service_identity" "agente" {
  provider = google-beta
  for_each = local.identidades_beta

  project = google_project.proyecto.project_id
  service = each.value

  depends_on = [google_project_service.api]
}

data "google_storage_project_service_account" "agente" {
  count = local.con_storage ? 1 : 0

  project = google_project.proyecto.project_id

  depends_on = [google_project_service.api]
}

data "google_bigquery_default_service_account" "agente" {
  count = local.con_bigquery ? 1 : 0

  project = google_project.proyecto.project_id

  depends_on = [google_project_service.api]
}

resource "google_compute_shared_vpc_service_project" "servicio" {
  count = local.con_host ? 1 : 0

  host_project    = var.proyecto_host
  service_project = google_project.proyecto.project_id

  depends_on = [google_project_service.api]

  lifecycle {
    precondition {
      condition     = contains(var.apis, "compute.googleapis.com")
      error_message = "Para conectarse a la Shared VPC, apis debe incluir compute.googleapis.com."
    }
  }
}

resource "google_compute_subnetwork_iam_member" "usuario_red" {
  for_each = local.con_host ? local.usuarios_red : {}

  subnetwork = each.value.subred
  role       = "roles/compute.networkUser"
  member     = each.value.miembro

  depends_on = [google_project_service.api, google_project_service_identity.agente]
}

resource "google_project_iam_member" "gke_host" {
  count = local.con_host && local.con_gke ? 1 : 0

  project = var.proyecto_host
  role    = "roles/container.hostServiceAgentUser"
  member  = local.agente_gke

  depends_on = [google_project_service.api, google_project_service_identity.agente]
}
