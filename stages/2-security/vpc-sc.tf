locals {
  reglas_ingreso_base = {
    pipeline-terraform = {
      identidades    = local.identidades_pipeline
      niveles_acceso = ["*"]
    }
  }

  # Las notificaciones de SCC (1-org) publican en un tema de Pub/Sub del proyecto security. Su agente
  # solo existe después de activar SCC en la organización, y el perímetro rechaza cuentas inexistentes
  regla_scc = var.habilitar_scc ? {
    notificaciones-scc = {
      identidades      = ["serviceAccount:service-org-${var.org_id}@gcp-sa-scc-notification.iam.gserviceaccount.com"]
      niveles_acceso   = ["*"]
      recursos_destino = ["projects/${var.proyecto_seguridad.numero}"]
      servicios        = ["pubsub.googleapis.com"]
    }
  } : {}

  # El módulo vpc-sc no filtra por método: lo que limita a estas cuentas es que su IAM es de solo
  # lectura. Sin cuentas no hay regla, porque una regla sin identidades admite a cualquiera
  regla_plan = length(local.identidades_plan) > 0 ? {
    plan-terraform = {
      identidades    = local.identidades_plan
      niveles_acceso = ["*"]
      servicios      = ["*"]
    }
  } : {}

  # Cloud Billing publica los avisos de presupuesto en el tópico de cost-guard (4-ai-platform)
  # desde fuera del perímetro. La alerta de GPU ociosa no necesita regla: la publica el agente
  # de Monitoring del mismo proyecto, dentro del perímetro
  regla_presupuestos = contains(keys(var.proyectos_ia), "ai-platform") ? {
    avisos-presupuesto = {
      identidades      = ["serviceAccount:billing-budget-alert@system.gserviceaccount.com"]
      niveles_acceso   = ["*"]
      recursos_destino = ["projects/${var.proyectos_ia["ai-platform"].numero}"]
      servicios        = ["pubsub.googleapis.com"]
    }
  } : {}

  # El sink de auditoría de la organización (1-org) escribe desde fuera del perímetro en el bucket
  # de logs del proyecto logging, que está dentro
  # Si 1-org puso logging dentro de security, numero_proyecto_logging es el número de security
  numero_logging = var.numero_proyecto_logging != null ? var.numero_proyecto_logging : lookup(var.proyectos_perimetro_extra, "logging", null)

  regla_sink_auditoria = local.numero_logging != null ? {
    sink-auditoria = {
      identidades      = ["serviceAccount:service-org-${var.org_id}@gcp-sa-logging.iam.gserviceaccount.com"]
      niveles_acceso   = ["*"]
      recursos_destino = ["projects/${local.numero_logging}"]
      servicios        = ["logging.googleapis.com"]
    }
  } : {}

  # Cloud Build construye las funciones (cost-guard) con workers fuera de la red del perímetro: lee el
  # código, escribe la imagen en Artifact Registry y sus logs
  regla_build = length(var.cuentas_build) > 0 ? {
    build-funciones = {
      identidades    = [for c in var.cuentas_build : "serviceAccount:${c}"]
      niveles_acceso = ["*"]
      servicios      = ["artifactregistry.googleapis.com", "logging.googleapis.com", "storage.googleapis.com"]
    }
  } : {}

  # La función de cost-guard (Cloud Run functions) llama a las APIs de los sandboxes sin pasar por la
  # red del perímetro; sin esta regla, en modo aplicado no podría detener nada
  regla_cost_guard = length(var.cuentas_cost_guard) > 0 ? {
    apagado-cost-guard = {
      identidades    = [for c in var.cuentas_cost_guard : "serviceAccount:${c}"]
      niveles_acceso = ["*"]
      servicios      = ["compute.googleapis.com", "notebooks.googleapis.com", "aiplatform.googleapis.com", "container.googleapis.com", "tpu.googleapis.com"]
    }
  } : {}

  # La exportación de facturación escribe desde fuera en el dataset del proyecto de logging
  regla_facturacion = length(var.identidades_facturacion) > 0 && local.numero_logging != null ? {
    exportacion-facturacion = {
      identidades      = var.identidades_facturacion
      niveles_acceso   = ["*"]
      recursos_destino = ["projects/${local.numero_logging}"]
      servicios        = ["bigquery.googleapis.com"]
    }
  } : {}

  reglas_ingreso = merge(local.reglas_ingreso_base, local.regla_scc, local.regla_plan, local.regla_presupuestos, local.regla_sink_auditoria, local.regla_build, local.regla_cost_guard, local.regla_facturacion)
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
