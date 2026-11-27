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
  llave_artifactregistry = local.llaves["artifactregistry"]
  llave_storage          = local.llaves["storage"]
  llave_aiplatform       = local.llaves["aiplatform"]
  etiquetas              = local.etiquetas

  depends_on = [module.proyecto]
}
