locals {
  subred_gke = "snet-ai-platform-${local.sufijo_region}"

  gke = {
    subred              = var.subredes[local.subred_gke].self_link
    rango_pods          = "gke-pods-${local.sufijo_region}"
    rango_services      = "gke-services-${local.sufijo_region}"
    rango_control_plane = var.rangos_control_plane_gke[var.region]
    # Los ingenieros de ML usan kubectl desde Workbench en sus sandboxes
    redes_autorizadas = {
      (local.subred_gke) = var.subredes[local.subred_gke].cidr
      sandboxes          = var.bloque_sandboxes[var.region]
    }
  }
}

module "gke" {
  source = "../../modules/gke-gpu"

  proyecto            = module.proyecto["ai-platform"].project_id
  nombre              = "${var.prefijo_empresa}-gke-gpu"
  region              = var.region
  red                 = var.red_spoke.self_link
  subred              = local.gke.subred
  rango_pods          = local.gke.rango_pods
  rango_services      = local.gke.rango_services
  rango_control_plane = local.gke.rango_control_plane
  redes_autorizadas   = local.gke.redes_autorizadas
  llave_compute       = local.llaves["compute"]
  gpu_node_pools      = var.gpu_node_pools
  etiquetas           = local.etiquetas

  depends_on = [module.proyecto]
}

resource "google_project_iam_member" "gke_developer" {
  for_each = toset(var.grupos_gke)

  project = module.proyecto["ai-platform"].project_id
  role    = "roles/container.developer"
  member  = each.value
}
