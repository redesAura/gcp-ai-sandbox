locals {
  roles_org_por_grupo = {
    plataforma = [
      "roles/resourcemanager.organizationViewer",
      "roles/resourcemanager.folderViewer",
      "roles/orgpolicy.policyViewer",
      "roles/iam.securityReviewer",
    ]
    seguridad = [
      "roles/iam.securityReviewer",
      "roles/securitycenter.adminViewer",
      "roles/orgpolicy.policyViewer",
    ]
    facturacion = [
      "roles/billing.viewer",
    ]
  }

  roles_logging_por_grupo = {
    plataforma  = ["roles/logging.viewer"]
    seguridad   = ["roles/logging.privateLogViewer"]
    auditoria   = ["roles/logging.viewer", "roles/logging.privateLogViewer", "roles/bigquery.user"]
    facturacion = ["roles/bigquery.user"]
  }

  roles_facturacion_por_grupo = {
    facturacion = ["roles/bigquery.dataViewer"]
  }

  # Roles de las cuentas del pipeline que solo hacen falta en un proyecto de common
  roles_pipeline_por_proyecto = {
    net-hub = {
      "3-networks" = [
        "roles/compute.networkAdmin",
        "roles/compute.securityAdmin",
        "roles/dns.admin",
        "roles/networkconnectivity.hubAdmin",
        "roles/networkconnectivity.spokeAdmin",
        "roles/servicenetworking.networksAdmin",
      ]
    }
    security = {
      "2-security" = [
        "roles/cloudkms.admin",
        "roles/secretmanager.admin",
        "roles/serviceusage.serviceUsageAdmin",
      ]
    }
  }

  roles_pipeline_ai_sandbox = {
    "4-ai-platform" = [
      "roles/resourcemanager.projectCreator",
      "roles/modelarmor.floorSettingsAdmin",
    ]
  }

  # Etapas que asignan la tag sensibilidad a buckets y datasets
  usuarios_tag_sensibilidad = ["4-ai-platform"]

  # Roles que 5-sandboxes asigna a los grupos de cada equipo dentro de su proyecto aisbx-<equipo>
  roles_por_perfil = {
    cientifico_datos = [
      "roles/aiplatform.user",
      "roles/notebooks.admin",
      "roles/bigquery.user",
      "roles/storage.objectUser",
      "roles/artifactregistry.reader",
      "roles/iam.serviceAccountUser",
      "roles/logging.viewer",
      "roles/monitoring.viewer",
    ]
    ingeniero_ml = [
      "roles/aiplatform.user",
      "roles/notebooks.admin",
      "roles/bigquery.user",
      "roles/storage.objectUser",
      "roles/artifactregistry.writer",
      "roles/iam.serviceAccountUser",
      "roles/container.clusterAdmin",
      "roles/container.developer",
      "roles/logging.viewer",
      "roles/monitoring.viewer",
    ]
    lider_equipo = [
      "roles/browser",
      "roles/aiplatform.viewer",
      "roles/logging.viewer",
      "roles/monitoring.viewer",
    ]
    revisor = [
      "roles/browser",
      "roles/aiplatform.viewer",
      "roles/logging.viewer",
      "roles/monitoring.viewer",
    ]
  }

  asignaciones_org     = flatten([for g, roles in local.roles_org_por_grupo : [for r in roles : { grupo = g, rol = r }]])
  asignaciones_logging = flatten([for g, roles in local.roles_logging_por_grupo : [for r in roles : { grupo = g, rol = r }]])
  asignaciones_pipeline = flatten([
    for proyecto, etapas in local.roles_pipeline_por_proyecto : [
      for etapa, roles in etapas : [
        for r in roles : { proyecto = proyecto, etapa = etapa, rol = r } if contains(keys(var.cuentas_pipeline), etapa)
      ]
    ]
  ])
  asignaciones_ai_sandbox = flatten([
    for etapa, roles in local.roles_pipeline_ai_sandbox : [
      for r in roles : { etapa = etapa, rol = r } if contains(keys(var.cuentas_pipeline), etapa)
    ]
  ])
  asignaciones_facturacion = flatten([for g, roles in local.roles_facturacion_por_grupo : [for r in roles : { grupo = g, rol = r }]])
}

resource "google_organization_iam_member" "grupos" {
  for_each = { for a in local.asignaciones_org : "${a.grupo}/${a.rol}" => a }

  org_id = var.org_id
  role   = each.value.rol
  member = "group:${var.grupos[each.value.grupo]}"
}

resource "google_project_iam_member" "grupos" {
  for_each = { for a in local.asignaciones_logging : "${a.grupo}/${a.rol}" => a }

  project = local.proyecto_logging
  role    = each.value.rol
  member  = "group:${var.grupos[each.value.grupo]}"
}

resource "google_bigquery_dataset_iam_member" "grupos" {
  for_each = { for a in local.asignaciones_facturacion : "${a.grupo}/${a.rol}" => a }

  project    = local.proyecto_logging
  dataset_id = google_bigquery_dataset.facturacion.dataset_id
  role       = each.value.rol
  member     = "group:${var.grupos[each.value.grupo]}"
}

resource "google_project_iam_member" "pipeline" {
  for_each = { for a in local.asignaciones_pipeline : "${a.proyecto}/${a.etapa}/${a.rol}" => a }

  project = google_project.common[each.value.proyecto].project_id
  role    = each.value.rol
  member  = "serviceAccount:${var.cuentas_pipeline[each.value.etapa]}"
}

resource "google_folder_iam_member" "pipeline_ai_sandbox" {
  for_each = { for a in local.asignaciones_ai_sandbox : "${a.etapa}/${a.rol}" => a }

  folder = google_folder.ai_sandbox.name
  role   = each.value.rol
  member = "serviceAccount:${var.cuentas_pipeline[each.value.etapa]}"
}

resource "google_tags_tag_key_iam_member" "pipeline_sensibilidad" {
  for_each = toset([for etapa in local.usuarios_tag_sensibilidad : etapa if contains(keys(var.cuentas_pipeline), etapa)])

  tag_key = google_tags_tag_key.org["sensibilidad"].name
  role    = "roles/resourcemanager.tagUser"
  member  = "serviceAccount:${var.cuentas_pipeline[each.value]}"
}

# 4-ai-platform solo puede dar en net-hub el rol que necesita el agente de GKE de ai-platform
resource "google_project_iam_member" "pipeline_gke_host" {
  count = contains(keys(var.cuentas_pipeline), "4-ai-platform") ? 1 : 0

  project = google_project.common["net-hub"].project_id
  role    = "roles/resourcemanager.projectIamAdmin"
  member  = "serviceAccount:${var.cuentas_pipeline["4-ai-platform"]}"

  condition {
    title      = "solo-host-service-agent-user"
    expression = "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/container.hostServiceAgentUser'])"
  }
}
