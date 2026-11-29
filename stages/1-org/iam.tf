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

  # Quien configura la exportación de facturación en la consola necesita bigquery.datasets.update
  roles_facturacion_por_grupo = {
    facturacion = ["roles/bigquery.dataOwner"]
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
        # Rol personalizado con el que 5-sandboxes da acceso a las llaves
        "roles/iam.roleAdmin",
      ]
    }
  }

  roles_pipeline_ai_sandbox = {
    "4-ai-platform" = [
      "roles/resourcemanager.projectCreator",
      "roles/modelarmor.floorSettingsAdmin",
    ]
  }

  # Los sandboxes vencidos se borran
  roles_pipeline_equipos = {
    "5-sandboxes" = [
      "roles/resourcemanager.projectCreator",
      "roles/resourcemanager.projectDeleter",
    ]
  }

  # Lo que necesita 5-sandboxes para la subred y la regla de firewall de cada equipo, sin administrar la red
  permisos_red_sandboxes = [
    "compute.subnetworks.create",
    "compute.subnetworks.delete",
    "compute.subnetworks.get",
    "compute.subnetworks.update",
    "compute.subnetworks.use",
    "compute.subnetworks.setPrivateIpGoogleAccess",
    "compute.firewalls.create",
    "compute.firewalls.delete",
    "compute.firewalls.get",
    "compute.firewalls.update",
    "compute.networks.get",
    "compute.networks.updatePolicy",
    "compute.regionOperations.get",
    "compute.globalOperations.get",
  ]

  # Roles que cada etapa puede dar en net-hub a los agentes de sus proyectos (Shared VPC)
  roles_delegables_net_hub = {
    "4-ai-platform" = ["roles/container.hostServiceAgentUser"]
  }

  # Solo las llamadas que hace la función de cost-guard (modules/cost-guard/funcion/main.py)
  permisos_cost_guard = [
    "compute.instances.list",
    "compute.instances.get",
    "compute.instances.stop",
    "compute.zoneOperations.get",
    "notebooks.instances.list",
    "notebooks.instances.get",
    "notebooks.instances.stop",
    "container.clusters.list",
    "container.clusters.get",
    "container.clusters.update",
    "container.operations.get",
    "aiplatform.endpoints.list",
    "aiplatform.endpoints.get",
    "aiplatform.endpoints.undeploy",
    "tpu.locations.list",
    "tpu.nodes.list",
    "tpu.nodes.get",
    "tpu.nodes.stop",
    "tpu.operations.get",
    "aiplatform.customJobs.list",
    "aiplatform.customJobs.cancel",
    "aiplatform.hyperparameterTuningJobs.list",
    "aiplatform.hyperparameterTuningJobs.cancel",
    "aiplatform.pipelineJobs.list",
    "aiplatform.pipelineJobs.cancel",
    "resourcemanager.projects.get",
  ]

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
      "roles/logging.viewer",
      "roles/monitoring.viewer",
    ]
    ingeniero_ml = [
      "roles/aiplatform.user",
      "roles/notebooks.admin",
      "roles/bigquery.user",
      "roles/storage.objectUser",
      "roles/artifactregistry.writer",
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
  asignaciones_equipos = flatten([
    for etapa, roles in local.roles_pipeline_equipos : [
      for r in roles : { etapa = etapa, rol = r } if contains(keys(var.cuentas_pipeline), etapa)
    ]
  ])
  asignaciones_facturacion = flatten([for g, roles in local.roles_facturacion_por_grupo : [for r in roles : { grupo = g, rol = r }]])

  # Un correo sin prefijo es un grupo de Cloud Identity. Si varias funciones apuntan al mismo
  # miembro (una organización sin grupos), cada rol se le da una sola vez
  miembros_grupos = { for g, correo in var.grupos : g => strcontains(correo, ":") ? correo : "group:${correo}" }

  asignaciones_org_unicas         = { for k, v in { for a in local.asignaciones_org : "${local.miembros_grupos[a.grupo]}/${a.rol}" => a... } : k => v[0] }
  asignaciones_logging_unicas     = { for k, v in { for a in local.asignaciones_logging : "${local.miembros_grupos[a.grupo]}/${a.rol}" => a... } : k => v[0] }
  asignaciones_facturacion_unicas = { for k, v in { for a in local.asignaciones_facturacion : "${local.miembros_grupos[a.grupo]}/${a.rol}" => a... } : k => v[0] }
}

resource "google_organization_iam_member" "grupos" {
  for_each = local.asignaciones_org_unicas

  org_id = var.org_id
  role   = each.value.rol
  member = local.miembros_grupos[each.value.grupo]
}

resource "google_project_iam_member" "grupos" {
  for_each = local.asignaciones_logging_unicas

  project = local.proyecto_logging
  role    = each.value.rol
  member  = local.miembros_grupos[each.value.grupo]
}

resource "google_bigquery_dataset_iam_member" "grupos" {
  for_each = local.asignaciones_facturacion_unicas

  project    = local.proyecto_logging
  dataset_id = google_bigquery_dataset.facturacion.dataset_id
  role       = each.value.rol
  member     = local.miembros_grupos[each.value.grupo]
}

# La vista de costos de 4-ai-platform se crea sobre la exportación de facturación
resource "google_bigquery_dataset_iam_member" "pipeline_facturacion" {
  count = contains(keys(var.cuentas_pipeline), "4-ai-platform") ? 1 : 0

  project    = local.proyecto_logging
  dataset_id = google_bigquery_dataset.facturacion.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${var.cuentas_pipeline["4-ai-platform"]}"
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

resource "google_folder_iam_member" "pipeline_equipos" {
  for_each = { for a in local.asignaciones_equipos : "${a.etapa}/${a.rol}" => a }

  folder = google_folder.equipos.name
  role   = each.value.rol
  member = "serviceAccount:${var.cuentas_pipeline[each.value.etapa]}"
}

resource "google_tags_tag_key_iam_member" "pipeline_sensibilidad" {
  for_each = toset([for etapa in local.usuarios_tag_sensibilidad : etapa if contains(keys(var.cuentas_pipeline), etapa)])

  tag_key = google_tags_tag_key.org["sensibilidad"].name
  role    = "roles/resourcemanager.tagUser"
  member  = "serviceAccount:${var.cuentas_pipeline[each.value]}"
}

# Cada etapa solo puede dar en net-hub los roles que necesitan los agentes de sus proyectos
resource "google_project_iam_member" "pipeline_iam_net_hub" {
  for_each = { for etapa, roles in local.roles_delegables_net_hub : etapa => roles if contains(keys(var.cuentas_pipeline), etapa) }

  project = google_project.common["net-hub"].project_id
  role    = "roles/resourcemanager.projectIamAdmin"
  member  = "serviceAccount:${var.cuentas_pipeline[each.key]}"

  condition {
    title      = "solo-roles-de-shared-vpc"
    expression = "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([${join(", ", [for r in each.value : "'${r}'"])}])"
  }
}

moved {
  from = google_project_iam_member.pipeline_gke_host[0]
  to   = google_project_iam_member.pipeline_iam_net_hub["4-ai-platform"]
}

# Rol de organización para poder darlo en una carpeta
resource "google_organization_iam_custom_role" "apagado_cost_guard" {
  org_id      = var.org_id
  role_id     = "apagadoCostGuard"
  title       = "Apagado por costo"
  description = "Detener VM, TPU y Workbench, escalar node pools a cero, retirar modelos de endpoints y cancelar trabajos de Vertex AI"
  permissions = local.permisos_cost_guard
}

# La función de cost-guard (4-ai-platform) apaga GPU, Workbench, node pools y endpoints en cualquier sandbox.
# Solo en equipos: un aviso falso nunca puede apagar ai-platform ni ai-data
resource "google_folder_iam_member" "cost_guard" {
  count = var.cuenta_cost_guard == null ? 0 : 1

  folder = google_folder.equipos.name
  role   = google_organization_iam_custom_role.apagado_cost_guard.name
  member = "serviceAccount:${var.cuenta_cost_guard}"
}

# Las condiciones por nombre no sirven aquí: no todas las llamadas de compute traen el nombre del recurso
resource "google_project_iam_custom_role" "red_sandboxes" {
  project     = google_project.common["net-hub"].project_id
  role_id     = "redSandboxes"
  title       = "Subredes y firewall de los sandboxes"
  description = "Crear, cambiar y borrar las subredes y reglas de firewall de cada equipo en la Shared VPC"
  permissions = local.permisos_red_sandboxes
}

resource "google_project_iam_member" "pipeline_red_sandboxes" {
  count = contains(keys(var.cuentas_pipeline), "5-sandboxes") ? 1 : 0

  project = google_project.common["net-hub"].project_id
  role    = google_project_iam_custom_role.red_sandboxes.name
  member  = "serviceAccount:${var.cuentas_pipeline["5-sandboxes"]}"
}

# networkUser de cada equipo en su propia subred, con condición: solo ese rol y solo subredes <prefijo>-aisbx-
resource "google_project_iam_custom_role" "iam_subredes_sandboxes" {
  project     = google_project.common["net-hub"].project_id
  role_id     = "iamSubredesSandboxes"
  title       = "IAM de las subredes de los sandboxes"
  description = "Dar networkUser en la subred de cada equipo"
  permissions = ["compute.subnetworks.getIamPolicy", "compute.subnetworks.setIamPolicy"]
}

resource "google_project_iam_member" "pipeline_iam_subredes_sandboxes" {
  count = contains(keys(var.cuentas_pipeline), "5-sandboxes") ? 1 : 0

  project = google_project.common["net-hub"].project_id
  role    = google_project_iam_custom_role.iam_subredes_sandboxes.name
  member  = "serviceAccount:${var.cuentas_pipeline["5-sandboxes"]}"

  condition {
    title      = "solo-network-user-en-subredes-aisbx"
    expression = "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/compute.networkUser']) && resource.name.extract('subnetworks/{nombre}').startsWith('${var.prefijo_empresa}-aisbx-')"
  }
}
