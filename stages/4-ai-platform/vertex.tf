locals {
  mlops = {
    llave_artifactregistry = local.llaves["artifactregistry"]
    llave_storage          = local.llaves["storage"]
    llave_aiplatform       = local.llaves["aiplatform"]
  }

  guardrails = {
    carpeta        = var.carpeta_ai_sandbox
    dias_retencion = var.prompt_log_retention_days
    llave_bigquery = local.llaves["bigquery"]
  }
}

module "modelos" {
  source = "../../modules/vertex-models"

  padre              = var.carpeta_ai_sandbox
  modelos_permitidos = var.allowed_models
}

module "mlops" {
  source = "../../modules/mlops"

  proyecto               = module.proyecto["ai-platform"].project_id
  nombre                 = "${var.prefijo_empresa}-mlops"
  region                 = var.region
  llave_artifactregistry = local.mlops.llave_artifactregistry
  llave_storage          = local.mlops.llave_storage
  llave_aiplatform       = local.mlops.llave_aiplatform
  etiquetas              = local.etiquetas

  depends_on = [module.proyecto]
}

module "guardrails" {
  source = "../../modules/ai-guardrails"

  proyecto       = module.proyecto["ai-platform"].project_id
  nombre         = "${var.prefijo_empresa}-guardrails"
  region         = var.region
  carpeta        = local.guardrails.carpeta
  dias_retencion = local.guardrails.dias_retencion
  llave_bigquery = local.guardrails.llave_bigquery
  etiquetas      = local.etiquetas

  depends_on = [module.proyecto]
}

# Sin este rol el piso de Model Armor no puede revisar las llamadas a Gemini de los pipelines
resource "google_project_iam_member" "vertex_model_armor" {
  project = module.proyecto["ai-platform"].project_id
  role    = "roles/modelarmor.user"
  member  = "serviceAccount:${module.proyecto["ai-platform"].agentes["aiplatform.googleapis.com"]}"
}
