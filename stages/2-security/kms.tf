# El agente de Secret Manager se crea al primer uso; se fuerza antes de darle permisos sobre la llave
resource "google_project_service_identity" "secretmanager" {
  provider = google-beta

  project = var.proyecto_seguridad.id
  service = "secretmanager.googleapis.com"
}

module "kms" {
  source = "../../modules/kms"

  proyecto      = var.proyecto_seguridad.id
  nombre        = "${var.prefijo_empresa}-cmek"
  ubicaciones   = var.ubicaciones_kms
  llaves        = local.llaves
  rotacion      = var.rotacion_llaves
  encriptadores = local.encriptadores
  etiquetas     = local.etiquetas

  depends_on = [google_project_service_identity.secretmanager]
}
