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

# Solo las llaves que usan los sandboxes; nunca secretmanager, logging ni dataflow
resource "google_kms_crypto_key_iam_member" "concesor_sandboxes" {
  for_each = contains(keys(var.cuentas_pipeline), "5-sandboxes") ? {
    for par in setproduct(var.ubicaciones_kms, local.llaves_sandboxes) : "${par[0]}/${par[1]}" => module.kms.llaves[par[0]][par[1]]
  } : {}

  crypto_key_id = each.value
  role          = google_project_iam_custom_role.concesor_llaves.name
  member        = "serviceAccount:${var.cuentas_pipeline["5-sandboxes"]}"

  condition {
    title      = "solo-encrypter-decrypter"
    expression = "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/cloudkms.cryptoKeyEncrypterDecrypter'])"
  }
}
