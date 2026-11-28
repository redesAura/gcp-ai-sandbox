locals {
  # Mismas plantillas que local.agentes de 2-security (%s es el número de proyecto), cada una con la API
  # que hace existir al agente. Solo se da permiso a los agentes de las APIs que el sandbox activa
  agentes_cmek = {
    storage = {
      storage = { plantilla = "service-%s@gs-project-accounts.iam.gserviceaccount.com", api = "storage.googleapis.com" }
    }
    bigquery = {
      bigquery = { plantilla = "bq-%s@bigquery-encryption.iam.gserviceaccount.com", api = "bigquery.googleapis.com" }
    }
    compute = {
      compute   = { plantilla = "service-%s@compute-system.iam.gserviceaccount.com", api = "compute.googleapis.com" }
      gke       = { plantilla = "service-%s@container-engine-robot.iam.gserviceaccount.com", api = "container.googleapis.com" }
      notebooks = { plantilla = "service-%s@gcp-sa-notebooks.iam.gserviceaccount.com", api = "notebooks.googleapis.com" }
    }
    aiplatform = {
      aiplatform = { plantilla = "service-%s@gcp-sa-aiplatform.iam.gserviceaccount.com", api = "aiplatform.googleapis.com" }
    }
    run = {
      run = { plantilla = "service-%s@serverless-robot-prod.iam.gserviceaccount.com", api = "run.googleapis.com" }
    }
  }

  permisos_cmek = merge([
    for n, s in local.sandboxes : merge([
      for llave, agentes in local.agentes_cmek : {
        for agente, a in agentes : "${n}/${llave}/${agente}" => {
          equipo    = n
          llave     = llave
          plantilla = a.plantilla
        } if contains(s.apis, a.api)
      }
    ]...)
  ]...)
}

resource "google_kms_crypto_key_iam_member" "cmek" {
  for_each = local.permisos_cmek

  crypto_key_id = local.llaves[each.value.llave]
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = "serviceAccount:${format(each.value.plantilla, module.proyecto[each.value.equipo].numero)}"

  # Los agentes se crean dentro de project-factory
  depends_on = [module.proyecto]
}
