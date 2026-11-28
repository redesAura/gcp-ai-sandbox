locals {
  etiquetas = {
    team        = "plataforma"
    owner       = var.owner
    cost_center = var.cost_center
    expires     = "never"
    managed_by  = "terraform"
  }

  # Agentes de servicio que cifran con CMEK en cada proyecto de IA; %s es el número de proyecto.
  # Un proyecto con compute en servicios debe tener activas container y notebooks, y uno con
  # artifactregistry, cloudfunctions y run (las funciones compilan su imagen en un repositorio CMEK;
  # Cloud Functions con CMEK también exige el agente de Cloud Storage)
  agentes = {
    storage          = ["service-%s@gs-project-accounts.iam.gserviceaccount.com"]
    bigquery         = ["bq-%s@bigquery-encryption.iam.gserviceaccount.com"]
    compute          = ["service-%s@compute-system.iam.gserviceaccount.com", "service-%s@container-engine-robot.iam.gserviceaccount.com", "service-%s@gcp-sa-notebooks.iam.gserviceaccount.com"]
    aiplatform       = ["service-%s@gcp-sa-aiplatform.iam.gserviceaccount.com"]
    artifactregistry = ["service-%s@gcp-sa-artifactregistry.iam.gserviceaccount.com", "service-%s@gcf-admin-robot.iam.gserviceaccount.com", "service-%s@serverless-robot-prod.iam.gserviceaccount.com", "service-%s@gs-project-accounts.iam.gserviceaccount.com"]
    pubsub           = ["service-%s@gcp-sa-pubsub.iam.gserviceaccount.com"]
    dataflow         = ["service-%s@dataflow-service-producer-prod.iam.gserviceaccount.com", "service-%s@compute-system.iam.gserviceaccount.com"]
    run              = ["service-%s@serverless-robot-prod.iam.gserviceaccount.com"]
  }

  llaves = concat(keys(local.agentes), ["secretmanager", "logging"])

  # Llaves cuyo acceso da 5-sandboxes a los agentes de cada sandbox
  llaves_sandboxes = ["storage", "bigquery", "compute", "aiplatform", "artifactregistry", "pubsub", "run"]

  encriptadores_ia = {
    for llave, plantillas in local.agentes : llave => distinct(flatten([
      for p in values(var.proyectos_ia) : [
        for plantilla in plantillas : "serviceAccount:${format(plantilla, p.numero)}"
      ] if contains(p.servicios, llave)
    ]))
  }

  encriptadores = {
    for llave in local.llaves : llave => distinct(concat(
      lookup(local.encriptadores_ia, llave, []),
      llave == "secretmanager" ? ["serviceAccount:service-${var.proyecto_seguridad.numero}@gcp-sa-secretmanager.iam.gserviceaccount.com"] : [],
      lookup(var.encriptadores_adicionales, llave, []),
    ))
  }

  identidades_pipeline = [for correo in values(var.cuentas_pipeline) : "serviceAccount:${correo}"]
  identidades_plan     = [for correo in values(var.cuentas_plan) : "serviceAccount:${correo}"]

  proyectos_perimetro = merge(
    { security = var.proyecto_seguridad.numero },
    { for nombre, p in var.proyectos_ia : nombre => p.numero },
    var.proyectos_perimetro_extra,
  )
}
