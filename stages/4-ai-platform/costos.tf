locals {
  cost_guard = {
    llave_pubsub           = local.llaves["pubsub"]
    llave_storage          = local.llaves["storage"]
    llave_artifactregistry = local.llaves["artifactregistry"]
  }

  # La vista de costos debe quedar en la región del dataset de facturación
  observabilidad = {
    region         = var.region_facturacion
    llave_bigquery = var.llaves_cmek[var.region_facturacion]["bigquery"]
  }
}

module "cost_guard" {
  source = "../../modules/cost-guard"

  proyecto               = module.proyecto["ai-platform"].project_id
  nombre                 = "${var.prefijo_empresa}-cost-guard"
  region                 = var.region
  prefijo_sandbox        = "${var.prefijo_empresa}-aisbx-"
  llave_pubsub           = local.cost_guard.llave_pubsub
  llave_storage          = local.cost_guard.llave_storage
  llave_artifactregistry = local.cost_guard.llave_artifactregistry
  etiquetas              = local.etiquetas

  depends_on = [module.proyecto]
}

module "observabilidad" {
  source = "../../modules/observability"

  proyecto            = module.proyecto["ai-platform"].project_id
  numero_proyecto     = module.proyecto["ai-platform"].numero
  nombre              = "${var.prefijo_empresa}-plataforma"
  topico_cost_guard   = module.cost_guard.topico
  dataset_facturacion = var.dataset_facturacion
  crear_vista_costos  = var.crear_vista_costos
  billing_account     = var.billing_account
  region              = local.observabilidad.region
  llave_bigquery      = local.observabilidad.llave_bigquery
  etiquetas           = local.etiquetas

  depends_on = [module.proyecto]
}
