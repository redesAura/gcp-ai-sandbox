output "proyectos" {
  description = "Proyectos de la plataforma: { ai-platform, ai-data } => { id, numero, servicios_cmek } (solo ai-platform si proyecto_datos_separado = false). numero y servicios_cmek van a proyectos_ia de 2-security como { numero, servicios }"
  value = {
    for nombre, p in module.proyecto : nombre => {
      id             = p.project_id
      numero         = p.numero
      servicios_cmek = local.servicios_cmek[nombre]
    }
  }
}

output "lago_datos" {
  description = "Lago de datos: proyecto, buckets { raw, curated } y datasets { curated }"
  value = {
    proyecto = module.proyecto[local.clave_datos].project_id
    buckets  = module.lago_datos.buckets
    datasets = module.lago_datos.datasets
  }
}

output "gke" {
  description = "Clúster compartido con GPU: { nombre, region, ubicacion, id }; ubicacion es la zona si el clúster es zonal"
  value = {
    nombre    = module.gke.nombre
    region    = module.gke.region
    ubicacion = module.gke.ubicacion
    id        = module.gke.id
  }
}

output "repositorios" {
  description = "Repositorios de Artifact Registry en ai-platform: formato (docker, kfp) => ID del repositorio"
  value       = module.mlops.repositorios
}

output "urls_repositorios" {
  description = "Dirección de cada repositorio de Artifact Registry en ai-platform: formato => <región>-<formato>.pkg.dev/<proyecto>/<repo>; docker es la base de las imágenes de agentes de 5-sandboxes"
  value       = module.mlops.urls_repositorios
}

output "vertex" {
  description = "Recursos compartidos de Vertex AI y guardrails; TensorBoard e index endpoints son por sandbox"
  value = {
    metadata_store         = module.mlops.metadata_store
    feature_store          = module.mlops.feature_store
    bucket_pipelines       = module.mlops.bucket_pipelines
    cuenta_pipelines       = module.mlops.cuenta_pipelines
    plantilla_model_armor  = module.guardrails.plantilla_model_armor
    piso_model_armor       = module.guardrails.piso_model_armor
    dataset_registro       = module.guardrails.dataset_registro
    prefijo_tabla_registro = module.guardrails.prefijo_tabla_registro
  }
}

output "cost_guard" {
  description = "Apagado por costo: { topico, funcion, cuenta_funcion }. topico va a los presupuestos de 5-sandboxes y cuenta_funcion a cuenta_cost_guard de 1-org"
  value = {
    topico         = module.cost_guard.topico
    funcion        = module.cost_guard.funcion
    cuenta_funcion = module.cost_guard.cuenta_funcion
  }
}

output "observabilidad" {
  description = "Tablero de GPU, alerta de GPU ociosa, SLO y vista de costos por equipo: { tablero, alerta_gpu_ociosa, slo, vista_costos }; vista_costos es null hasta que crear_vista_costos sea true"
  value = {
    tablero           = module.observabilidad.tablero
    alerta_gpu_ociosa = module.observabilidad.alerta_gpu_ociosa
    slo               = module.observabilidad.slo
    vista_costos      = module.observabilidad.vista_costos
  }
}
