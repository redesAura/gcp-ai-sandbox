locals {
  reglas_ingreso_base = {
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

  # El módulo vpc-sc no filtra por método: lo que limita a estas cuentas es que su IAM es de solo
  # lectura. Sin cuentas no hay regla, porque una regla sin identidades admite a cualquiera
  regla_plan = length(local.identidades_plan) > 0 ? {
    plan-terraform = {
      identidades    = local.identidades_plan
      niveles_acceso = ["*"]
      servicios      = ["*"]
    }
  } : {}

  reglas_ingreso = merge(local.reglas_ingreso_base, local.regla_plan)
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
