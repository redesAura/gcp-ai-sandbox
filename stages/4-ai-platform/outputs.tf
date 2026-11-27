output "proyectos" {
  description = "Proyectos de la plataforma: { ai-platform, ai-data } => { id, numero }. Los números van a proyectos_ia de 2-security"
  value       = { for nombre, p in module.proyecto : nombre => { id = p.project_id, numero = p.numero } }
}

output "lago_datos" {
  description = "Lago de datos: proyecto, buckets { raw, curated } y datasets { raw, curated }"
  value = {
    proyecto = module.proyecto["ai-data"].project_id
    buckets  = module.lago_datos.buckets
    datasets = module.lago_datos.datasets
  }
}

output "gke" {
  description = "Clúster compartido con GPU: { nombre, region, id }"
  value = {
    nombre = module.gke.nombre
    region = module.gke.region
    id     = module.gke.id
  }
}

output "repositorios" {
  description = "Repositorios de Artifact Registry en ai-platform: formato (docker, kfp) => ID del repositorio"
  value       = module.mlops.repositorios
}

output "vertex" {
  description = "Recursos compartidos de Vertex AI y guardrails; TensorBoard e index endpoints son por sandbox"
  value = {
    metadata_store        = module.mlops.metadata_store
    feature_store         = module.mlops.feature_store
    bucket_pipelines      = module.mlops.bucket_pipelines
    cuenta_pipelines      = module.mlops.cuenta_pipelines
    plantilla_model_armor = module.guardrails.plantilla_model_armor
    piso_model_armor      = module.guardrails.piso_model_armor
    dataset_registro      = module.guardrails.dataset_registro
    tabla_registro        = module.guardrails.tabla_registro
    modelos_permitidos    = module.modelos.valores_permitidos
  }
}
