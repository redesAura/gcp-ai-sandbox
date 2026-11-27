locals {
  nombre_subred_gke = "snet-ai-platform-${local.sufijo_region}"
  subred_gke        = var.subredes[local.nombre_subred_gke]
}

module "gke" {
  source = "../../modules/gke-gpu"

  proyecto            = module.ai_platform.project_id
  nombre              = "${var.prefijo_empresa}-gke-gpu"
  region              = var.region
  red                 = var.red_spoke.self_link
  subred              = local.subred_gke.self_link
  rango_pods          = "gke-pods-${local.sufijo_region}"
  rango_services      = "gke-services-${local.sufijo_region}"
  rango_control_plane = var.rangos_control_plane_gke[var.region]
  llave_compute       = local.llaves["compute"]
  gpu_node_pools      = var.gpu_node_pools
  etiquetas           = local.etiquetas

  # Los ingenieros de ML usan kubectl desde Workbench en sus sandboxes
  redes_autorizadas = {
    (local.nombre_subred_gke) = local.subred_gke.cidr
    sandboxes                 = var.bloque_sandboxes[var.region]
  }

  depends_on = [module.ai_platform]
}
