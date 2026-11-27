module "lago_datos" {
  source = "../../modules/data-lake"

  proyecto       = module.ai_data.project_id
  nombre         = "${var.prefijo_empresa}-ai-data-lago"
  region         = var.region
  llave_storage  = local.llaves["storage"]
  llave_bigquery = local.llaves["bigquery"]
  etiquetas      = local.etiquetas

  # El agente de DLP es el único que lee raw
  cuentas_dlp      = ["serviceAccount:${module.dlp.agente_dlp}"]
  escritores_raw   = var.escritores_raw
  lectores_curated = var.lectores_curated

  sensibilidad = {
    raw     = var.valores_tags["sensibilidad/alta"]
    curated = var.valores_tags["sensibilidad/baja"]
  }

  depends_on = [module.ai_data]
}

module "dlp" {
  source = "../../modules/dlp-pipeline"

  proyecto       = module.ai_data.project_id
  region         = var.region
  bucket_raw     = module.lago_datos.buckets["raw"]
  bucket_curated = module.lago_datos.buckets["curated"]
  llave_bigquery = local.llaves["bigquery"]
  etiquetas      = local.etiquetas

  depends_on = [module.ai_data]
}
