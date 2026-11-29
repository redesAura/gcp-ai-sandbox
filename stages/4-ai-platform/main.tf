locals {
  etiquetas = {
    team        = "plataforma"
    owner       = var.owner
    cost_center = var.cost_center
    expires     = "never"
    managed_by  = "terraform"
  }

  sufijo_region = { us-central1 = "usc1", us-east4 = "use4" }[var.region]

  llaves = var.llaves_cmek[var.region]

  proyectos_separados = {
    ai-platform = {
      apis = [
        "compute.googleapis.com",
        "container.googleapis.com",
        "aiplatform.googleapis.com",
        "artifactregistry.googleapis.com",
        "notebooks.googleapis.com",
        "pubsub.googleapis.com",
        "modelarmor.googleapis.com",
        "storage.googleapis.com",
        "bigquery.googleapis.com",
        "iam.googleapis.com",
        "logging.googleapis.com",
        "monitoring.googleapis.com",
        # Función de cost-guard (Cloud Functions de 2.ª generación)
        "cloudfunctions.googleapis.com",
        "cloudbuild.googleapis.com",
        "run.googleapis.com",
        "eventarc.googleapis.com",
      ]
      identidades = []
      # use4 es la región alterna para GPU
      subredes = ["snet-ai-platform-usc1", "snet-ai-platform-use4"]
    }
    ai-data = {
      # compute es necesario para unirse a la Shared VPC
      apis = [
        "compute.googleapis.com",
        "storage.googleapis.com",
        "bigquery.googleapis.com",
        "dlp.googleapis.com",
        "iam.googleapis.com",
        "logging.googleapis.com",
        # Las etiquetas de sensibilidad de los buckets se ligan con la API de Resource Manager
        "cloudresourcemanager.googleapis.com",
      ]
      identidades = ["dlp.googleapis.com"]
      subredes    = ["snet-ai-data-usc1"]
    }
  }

  # Con proyecto_datos_separado = false (cuentas con pocos proyectos, como un free trial) el lago de
  # datos y DLP viven en ai-platform
  proyectos = var.proyecto_datos_separado ? local.proyectos_separados : {
    ai-platform = {
      apis        = distinct(concat(local.proyectos_separados["ai-platform"].apis, local.proyectos_separados["ai-data"].apis))
      identidades = distinct(concat(local.proyectos_separados["ai-platform"].identidades, local.proyectos_separados["ai-data"].identidades))
      subredes    = distinct(concat(local.proyectos_separados["ai-platform"].subredes, local.proyectos_separados["ai-data"].subredes))
    }
  }

  clave_datos = var.proyecto_datos_separado ? "ai-data" : "ai-platform"

  # Llave de 2-security => APIs que deben estar activas para que existan sus agentes.
  # 2-security da la llave artifactregistry también a los agentes de Cloud Functions y Cloud Run
  apis_cmek = {
    storage          = ["storage.googleapis.com"]
    bigquery         = ["bigquery.googleapis.com"]
    compute          = ["compute.googleapis.com", "container.googleapis.com", "notebooks.googleapis.com"]
    aiplatform       = ["aiplatform.googleapis.com"]
    artifactregistry = ["artifactregistry.googleapis.com", "cloudfunctions.googleapis.com", "run.googleapis.com"]
    pubsub           = ["pubsub.googleapis.com"]
    dataflow         = ["dataflow.googleapis.com"]
    run              = ["run.googleapis.com"]
  }

  servicios_cmek = {
    for nombre, p in local.proyectos : nombre => [
      for llave, apis in local.apis_cmek : llave if alltrue([for a in apis : contains(p.apis, a)])
    ]
  }

  # Los agentes de storage y bigquery salen de data sources de project-factory y el de
  # compute-system existe al activar la API; el resto se fuerza antes de la segunda pasada de 2-security
  identidades = {
    for nombre, p in local.proyectos : nombre => distinct(concat(p.identidades, [
      for a in flatten([for llave in local.servicios_cmek[nombre] : local.apis_cmek[llave]]) : a
      if a != "compute.googleapis.com"
    ]))
  }
}

module "proyecto" {
  source   = "../../modules/project-factory"
  for_each = local.proyectos

  project_id      = "${var.prefijo_empresa}-${each.key}"
  carpeta         = var.carpeta_ai_sandbox
  billing_account = var.billing_account
  etiquetas       = local.etiquetas
  apis            = each.value.apis
  identidades     = local.identidades[each.key]

  politica_borrado = var.politica_borrado_proyectos

  proyecto_host = var.proyecto_host
  subredes      = { for s in each.value.subredes : s => var.subredes[s].id }
}
