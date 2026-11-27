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

# 5-sandboxes da a los agentes de cada sandbox acceso a las llaves sin ser administrador de KMS
resource "google_project_iam_custom_role" "concesor_llaves" {
  project     = var.proyecto_seguridad.id
  role_id     = "concesorLlaves"
  title       = "Concesor de llaves CMEK"
  description = "Leer las llaves y su política de IAM, y cambiar quién puede usarlas"
  permissions = [
    "cloudkms.cryptoKeys.get",
    "cloudkms.cryptoKeys.getIamPolicy",
    "cloudkms.cryptoKeys.setIamPolicy",
  ]
}

resource "google_kms_key_ring_iam_member" "concesor_sandboxes" {
  for_each = contains(keys(var.cuentas_pipeline), "5-sandboxes") ? toset(var.ubicaciones_kms) : toset([])

  key_ring_id = module.kms.anillos[each.key]
  role        = google_project_iam_custom_role.concesor_llaves.name
  member      = "serviceAccount:${var.cuentas_pipeline["5-sandboxes"]}"
}
