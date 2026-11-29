locals {
  proyectos_common_separados = {
    net-hub = [
      "compute.googleapis.com",
      # GKE con Shared VPC necesita la API también en el proyecto host
      "container.googleapis.com",
      "dns.googleapis.com",
      "networkconnectivity.googleapis.com",
      "servicenetworking.googleapis.com",
      "logging.googleapis.com",
    ]
    logging = [
      "logging.googleapis.com",
      "bigquery.googleapis.com",
      "bigquerydatatransfer.googleapis.com",
    ]
    security = [
      "cloudkms.googleapis.com",
      "secretmanager.googleapis.com",
      "accesscontextmanager.googleapis.com",
      "securitycenter.googleapis.com",
      "pubsub.googleapis.com",
      "dlp.googleapis.com",
      "logging.googleapis.com",
    ]
  }

  # Con proyecto_logging_separado = false (cuentas con pocos proyectos, como un free trial) lo de
  # logging vive en security y la salida proyectos["logging"] apunta a security
  proyectos_common = var.proyecto_logging_separado ? local.proyectos_common_separados : {
    net-hub  = local.proyectos_common_separados["net-hub"]
    security = distinct(concat(local.proyectos_common_separados["security"], local.proyectos_common_separados["logging"]))
  }

  clave_logging = var.proyecto_logging_separado ? "logging" : "security"

  apis_common = flatten([
    for proyecto, apis in local.proyectos_common : [
      for api in apis : { proyecto = proyecto, api = api }
    ]
  ])
}

resource "google_project" "common" {
  #checkov:skip=CKV2_GCP_5:La auditoría de todos los servicios se configura a nivel organización (logging.tf)
  for_each = local.proyectos_common

  name                = "${var.prefijo_empresa}-${each.key}"
  project_id          = "${var.prefijo_empresa}-${each.key}"
  folder_id           = google_folder.common.name
  billing_account     = var.billing_account
  labels              = local.etiquetas
  auto_create_network = false
  deletion_policy     = var.politica_borrado_proyectos
}

resource "google_project_service" "common" {
  for_each = { for a in local.apis_common : "${a.proyecto}/${a.api}" => a }

  project            = google_project.common[each.value.proyecto].project_id
  service            = each.value.api
  disable_on_destroy = false
}
