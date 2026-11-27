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
