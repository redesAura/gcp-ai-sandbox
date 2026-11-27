module "modelos" {
  source = "../../modules/vertex-models"

  padre              = var.carpeta_ai_sandbox
  modelos_permitidos = var.allowed_models
}
