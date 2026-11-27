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
}

module "ai_platform" {
  source = "../../modules/project-factory"

  project_id      = "${var.prefijo_empresa}-ai-platform"
  carpeta         = var.carpeta_ai_sandbox
  billing_account = var.billing_account
  etiquetas       = local.etiquetas

  apis = [
    "compute.googleapis.com",
    "container.googleapis.com",
    "aiplatform.googleapis.com",
    "artifactregistry.googleapis.com",
    "notebooks.googleapis.com",
    "pubsub.googleapis.com",
    "iam.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
  ]
  # Agentes que reciben permisos sobre las llaves CMEK en 2-security
  identidades = [
    "container.googleapis.com",
    "aiplatform.googleapis.com",
    "artifactregistry.googleapis.com",
    "notebooks.googleapis.com",
    "pubsub.googleapis.com",
  ]

  proyecto_host = var.proyecto_host
  # use4 es la región alterna para GPU
  subredes = {
    snet-ai-platform-usc1 = var.subredes["snet-ai-platform-usc1"].id
    snet-ai-platform-use4 = var.subredes["snet-ai-platform-use4"].id
  }
}

module "ai_data" {
  source = "../../modules/project-factory"

  project_id      = "${var.prefijo_empresa}-ai-data"
  carpeta         = var.carpeta_ai_sandbox
  billing_account = var.billing_account
  etiquetas       = local.etiquetas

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

  proyecto_host = var.proyecto_host
  subredes = {
    snet-ai-data-usc1 = var.subredes["snet-ai-data-usc1"].id
  }
}
