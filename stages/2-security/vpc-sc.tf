locals {
  reglas_ingreso = {
    pipeline-terraform = {
      identidades    = local.identidades_pipeline
      niveles_acceso = ["*"]
    }
    # Las notificaciones de SCC (1-org) publican en un tema de Pub/Sub del proyecto security
    notificaciones-scc = {
      identidades      = ["serviceAccount:service-org-${var.org_id}@gcp-sa-scc-notification.iam.gserviceaccount.com"]
      niveles_acceso   = ["*"]
      recursos_destino = ["projects/${var.proyecto_seguridad.numero}"]
      servicios        = ["pubsub.googleapis.com"]
    }
  }
}

module "vpc_sc" {
  source = "../../modules/vpc-sc"

  org_id                   = var.org_id
  access_policy_id         = var.access_policy_id
  nombre                   = "${var.prefijo_empresa}_aisbx"
  descripcion              = "Perímetro de los proyectos de IA, datos y seguridad"
  recursos                 = local.proyectos_perimetro
  servicios_restringidos   = var.servicios_restringidos
  servicios_accesibles_vpc = var.servicios_accesibles_vpc
  rangos_ip_permitidos     = var.rangos_ip_corporativos
  modo_prueba              = var.vpc_sc_modo_prueba

  reglas_ingreso = local.reglas_ingreso
}
