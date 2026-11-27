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

  proyectos = {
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
      ]
      # Agentes que reciben permisos sobre las llaves CMEK en 2-security; los de storage y
      # bigquery los crea project-factory porque sus APIs están activas
      identidades = [
        "container.googleapis.com",
        "aiplatform.googleapis.com",
        "artifactregistry.googleapis.com",
        "notebooks.googleapis.com",
        "pubsub.googleapis.com",
      ]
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
      ]
      identidades = ["dlp.googleapis.com"]
      subredes    = ["snet-ai-data-usc1"]
    }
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
  identidades     = each.value.identidades

  proyecto_host = var.proyecto_host
  subredes      = { for s in each.value.subredes : s => var.subredes[s].id }
}
