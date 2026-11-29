locals {
  # El agente de DLP es el único que lee raw
  cuentas_dlp = ["serviceAccount:${module.dlp.agente_dlp}"]

  sensibilidad = {
    raw     = var.valores_tags["sensibilidad/alta"]
    curated = var.valores_tags["sensibilidad/baja"]
  }
}

module "lago_datos" {
  source = "../../modules/data-lake"

  proyecto       = module.proyecto[local.clave_datos].project_id
  nombre         = "${var.prefijo_empresa}-ai-data-lago"
  region         = var.region
  llave_storage  = local.llaves["storage"]
  llave_bigquery = local.llaves["bigquery"]
  etiquetas      = local.etiquetas

  cuentas_dlp      = local.cuentas_dlp
  escritores_raw   = var.escritores_raw
  lectores_curated = var.lectores_curated
  sensibilidad     = local.sensibilidad

  depends_on = [module.proyecto]
}

# Sin depends_on: el agente de DLP sale de un data source y hay que conocerlo al planear,
# porque data-lake lo usa como llave de sus permisos
module "dlp" {
  source = "../../modules/dlp-pipeline"

  proyecto       = module.proyecto[local.clave_datos].project_id
  region         = var.region
  bucket_raw     = module.lago_datos.buckets["raw"]
  bucket_curated = module.lago_datos.buckets["curated"]
  llave_bigquery = local.llaves["bigquery"]
  etiquetas      = local.etiquetas
}
