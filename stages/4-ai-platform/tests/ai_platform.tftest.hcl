mock_provider "google" {
  mock_data "google_project" {
    defaults = {
      number = "333333333333"
    }
  }

  mock_resource "google_project" {
    defaults = {
      number = "222222222222"
    }
  }

  mock_resource "google_pubsub_topic" {
    defaults = {
      id = "projects/redesaura-ai-platform/topics/redesaura-cost-guard-avisos"
    }
  }

  mock_resource "google_service_account" {
    defaults = {
      email = "redesaura-cost-guard-fn@redesaura-ai-platform.iam.gserviceaccount.com"
      id    = "projects/redesaura-ai-platform/serviceAccounts/redesaura-cost-guard-fn@redesaura-ai-platform.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google-beta" {}

mock_provider "archive" {
  mock_data "archive_file" {
    defaults = {
      output_md5  = "0123456789abcdef0123456789abcdef"
      output_path = ".terraform/cost-guard-funcion.zip"
    }
  }
}

variables {
  prefijo_empresa    = "redesaura"
  carpeta_ai_sandbox = "folders/555555555555"
  billing_account    = "0123AB-4567CD-89EF01"
  proyecto_host      = "redesaura-net-hub"

  valores_tags = {
    "sensibilidad/alta" = "tagValues/111"
    "sensibilidad/baja" = "tagValues/333"
  }

  llaves_cmek = {
    us-central1 = {
      storage          = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/storage"
      bigquery         = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/bigquery"
      compute          = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/compute"
      aiplatform       = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/aiplatform"
      artifactregistry = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/artifactregistry"
      pubsub           = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/pubsub"
    }
    us-east4 = {
      storage          = "projects/redesaura-security/locations/us-east4/keyRings/redesaura-cmek/cryptoKeys/storage"
      bigquery         = "projects/redesaura-security/locations/us-east4/keyRings/redesaura-cmek/cryptoKeys/bigquery"
      compute          = "projects/redesaura-security/locations/us-east4/keyRings/redesaura-cmek/cryptoKeys/compute"
      aiplatform       = "projects/redesaura-security/locations/us-east4/keyRings/redesaura-cmek/cryptoKeys/aiplatform"
      artifactregistry = "projects/redesaura-security/locations/us-east4/keyRings/redesaura-cmek/cryptoKeys/artifactregistry"
      pubsub           = "projects/redesaura-security/locations/us-east4/keyRings/redesaura-cmek/cryptoKeys/pubsub"
    }
  }

  red_spoke = {
    nombre    = "redesaura-vpc-spoke"
    id        = "projects/redesaura-net-hub/global/networks/redesaura-vpc-spoke"
    self_link = "https://www.googleapis.com/compute/v1/projects/redesaura-net-hub/global/networks/redesaura-vpc-spoke"
  }

  subredes = {
    snet-ai-platform-usc1 = {
      id                 = "projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-ai-platform-usc1"
      self_link          = "https://www.googleapis.com/compute/v1/projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-ai-platform-usc1"
      region             = "us-central1"
      cidr               = "10.10.32.0/22"
      rangos_secundarios = { gke-pods-usc1 = "10.10.64.0/19", gke-services-usc1 = "10.10.36.0/22" }
    }
    snet-ai-platform-use4 = {
      id                 = "projects/redesaura-net-hub/regions/us-east4/subnetworks/snet-ai-platform-use4"
      self_link          = "https://www.googleapis.com/compute/v1/projects/redesaura-net-hub/regions/us-east4/subnetworks/snet-ai-platform-use4"
      region             = "us-east4"
      cidr               = "10.20.32.0/22"
      rangos_secundarios = { gke-pods-use4 = "10.20.64.0/20", gke-services-use4 = "10.20.36.0/22" }
    }
    snet-ai-data-usc1 = {
      id                 = "projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-ai-data-usc1"
      self_link          = "https://www.googleapis.com/compute/v1/projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-ai-data-usc1"
      region             = "us-central1"
      cidr               = "10.10.44.0/24"
      rangos_secundarios = {}
    }
  }

  rangos_control_plane_gke = { us-central1 = "10.10.40.0/28", us-east4 = "10.20.40.0/28" }
  bloque_sandboxes         = { us-central1 = "10.10.128.0/17", us-east4 = "10.20.128.0/17" }

  dataset_facturacion = "projects/redesaura-logging/datasets/facturacion"
}

run "proyectos_y_subredes" {
  command = plan

  assert {
    condition     = toset(keys(module.proyecto)) == toset(["ai-platform", "ai-data"])
    error_message = "La etapa debe crear exactamente ai-platform y ai-data."
  }

  assert {
    condition     = toset(local.proyectos["ai-data"].subredes) == toset(["snet-ai-data-usc1"])
    error_message = "ai-data solo debe usar la subred de datos."
  }

  assert {
    condition     = toset(local.proyectos["ai-platform"].subredes) == toset(["snet-ai-platform-usc1", "snet-ai-platform-use4"])
    error_message = "ai-platform solo debe usar las subredes de plataforma."
  }

  assert {
    condition     = alltrue([for api in ["compute.googleapis.com", "container.googleapis.com", "aiplatform.googleapis.com", "artifactregistry.googleapis.com", "notebooks.googleapis.com"] : contains(local.proyectos["ai-platform"].apis, api)])
    error_message = "ai-platform debe activar las APIs de GKE y Vertex AI."
  }

  assert {
    condition     = !contains(local.proyectos["ai-data"].apis, "container.googleapis.com") && alltrue([for api in ["compute.googleapis.com", "storage.googleapis.com", "bigquery.googleapis.com", "dlp.googleapis.com"] : contains(local.proyectos["ai-data"].apis, api)])
    error_message = "ai-data debe activar storage, bigquery, dlp y compute (para la Shared VPC), y no GKE."
  }

  assert {
    condition     = contains(local.identidades["ai-data"], "dlp.googleapis.com") && contains(local.identidades["ai-platform"], "container.googleapis.com")
    error_message = "Deben crearse los agentes de DLP y GKE para los permisos CMEK."
  }

  assert {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(local.etiquetas), k)])
    error_message = "Faltan etiquetas obligatorias."
  }
}

run "lago_con_llaves_de_la_region" {
  command = plan

  assert {
    condition     = local.llaves["storage"] == var.llaves_cmek["us-central1"]["storage"] && local.llaves["bigquery"] == var.llaves_cmek["us-central1"]["bigquery"]
    error_message = "El lago debe usar las llaves storage y bigquery de la región principal."
  }

  assert {
    condition     = local.sensibilidad == { raw = "tagValues/111", curated = "tagValues/333" }
    error_message = "raw debe llevar sensibilidad/alta y curated sensibilidad/baja."
  }

  assert {
    condition     = module.lago_datos.buckets["raw"] == "redesaura-ai-data-lago-raw" && module.lago_datos.buckets["curated"] == "redesaura-ai-data-lago-curated"
    error_message = "Los buckets deben llamarse <prefijo>-ai-data-lago-raw y -curated."
  }
}

run "region_alterna" {
  command = plan

  variables {
    region = "us-east4"
  }

  assert {
    condition     = local.llaves["storage"] == var.llaves_cmek["us-east4"]["storage"] && local.llaves["compute"] == var.llaves_cmek["us-east4"]["compute"]
    error_message = "Con region = us-east4 deben usarse las llaves de us-east4."
  }

  assert {
    condition     = local.gke.subred == var.subredes["snet-ai-platform-use4"].self_link && local.gke.rango_pods == "gke-pods-use4" && local.gke.rango_control_plane == "10.20.40.0/28"
    error_message = "Con region = us-east4 el clúster debe usar snet-ai-platform-use4 y sus rangos."
  }
}

run "dlp_unico_lector_de_raw" {
  command = plan

  variables {
    escritores_raw = ["group:cargas@empresa.com"]
  }

  assert {
    condition     = local.cuentas_dlp == ["serviceAccount:service-333333333333@dlp-api.iam.gserviceaccount.com"]
    error_message = "El agente de DLP de ai-data debe ser la única cuenta que lee raw."
  }

  assert {
    condition     = length(var.lectores_curated) == 0
    error_message = "Por defecto nadie más lee curated; el acceso de los sandboxes lo agrega 5-sandboxes."
  }
}

run "gke_en_subred_de_plataforma" {
  command = plan

  assert {
    condition     = local.gke.subred == var.subredes["snet-ai-platform-usc1"].self_link
    error_message = "El clúster debe usar snet-ai-platform-usc1."
  }

  assert {
    condition     = local.gke.rango_pods == "gke-pods-usc1" && local.gke.rango_services == "gke-services-usc1"
    error_message = "El clúster debe usar los rangos gke-pods-usc1 y gke-services-usc1."
  }

  assert {
    condition     = contains(keys(var.subredes["snet-ai-platform-usc1"].rangos_secundarios), local.gke.rango_pods) && contains(keys(var.subredes["snet-ai-platform-usc1"].rangos_secundarios), local.gke.rango_services)
    error_message = "Los rangos del clúster deben existir en la subred."
  }

  assert {
    condition     = local.gke.rango_control_plane == "10.10.40.0/28"
    error_message = "El control plane debe usar el /28 de us-central1."
  }

  assert {
    condition     = local.llaves["compute"] == var.llaves_cmek["us-central1"]["compute"]
    error_message = "El clúster debe usar la llave compute de la región principal."
  }

  assert {
    condition     = toset(values(local.gke.redes_autorizadas)) == toset(["10.10.32.0/22", "10.10.128.0/17"])
    error_message = "Solo la subred de plataforma y el bloque de sandboxes deben llegar al control plane."
  }
}

run "pools_gpu_por_defecto" {
  command = plan

  assert {
    condition     = toset(keys(var.gpu_node_pools)) == toset(["l4"])
    error_message = "Por defecto solo debe existir el pool l4."
  }

  assert {
    condition     = alltrue([for p in values(var.gpu_node_pools) : p.min == 0 && p.spot])
    error_message = "Los pools de GPU deben escalar desde 0 y ser Spot por defecto."
  }

  assert {
    condition     = var.gpu_node_pools["l4"].machine_type == "g2-standard-8" && var.gpu_node_pools["l4"].accelerator_type == "nvidia-l4" && var.gpu_node_pools["l4"].max == 8
    error_message = "El pool l4 debe ser g2-standard-8 con nvidia-l4 y máximo 8 nodos."
  }
}

run "pools_gpu_en_zonas_con_l4" {
  command = plan

  variables {
    gpu_node_pools = {
      l4   = { machine_type = "g2-standard-8", accelerator_type = "nvidia-l4", max = 8 }
      h100 = { machine_type = "a3-highgpu-8g", accelerator_type = "nvidia-h100-80gb", accelerator_count = 8, max = 1, zonas = ["us-central1-a"] }
    }
  }

  assert {
    condition     = toset(local.gpu_node_pools["l4"].zonas) == toset(["us-central1-a", "us-central1-b", "us-central1-c"])
    error_message = "Un pool sin zonas debe fijarse a las zonas con L4 de us-central1."
  }

  assert {
    condition     = local.gpu_node_pools["h100"].zonas == tolist(["us-central1-a"])
    error_message = "Un pool con zonas propias debe conservarlas."
  }
}

run "pools_gpu_en_zonas_con_l4_region_alterna" {
  command = plan

  variables {
    region = "us-east4"
  }

  assert {
    condition     = toset(local.gpu_node_pools["l4"].zonas) == toset(["us-east4-a", "us-east4-c"])
    error_message = "En us-east4 el pool l4 debe usar las zonas con L4 (a y c)."
  }
}

run "pool_sin_spot_explicito_queda_spot" {
  command = plan

  variables {
    gpu_node_pools = { a100 = { machine_type = "a2-highgpu-1g", accelerator_type = "nvidia-tesla-a100", max = 2 } }
  }

  assert {
    condition     = var.gpu_node_pools["a100"].spot && var.gpu_node_pools["a100"].min == 0
    error_message = "Un pool nuevo sin spot ni min debe quedar Spot y escalar desde 0."
  }
}

run "servicios_cmek_coinciden_con_apis" {
  command = plan

  assert {
    condition     = toset(local.servicios_cmek["ai-data"]) == toset(["storage", "bigquery"])
    error_message = "ai-data solo activa Storage y BigQuery entre los servicios con CMEK; 2-security no debe dar permisos a agentes que no existen."
  }

  assert {
    condition     = toset(local.servicios_cmek["ai-platform"]) == toset(["storage", "bigquery", "compute", "aiplatform", "artifactregistry", "pubsub", "run"])
    error_message = "ai-platform debe listar los servicios con CMEK que activa."
  }

  assert {
    condition = alltrue(flatten([
      for nombre, servicios in local.servicios_cmek : [
        for llave in servicios : [
          for api in local.apis_cmek[llave] : contains(local.proyectos[nombre].apis, api) && (contains(["storage.googleapis.com", "bigquery.googleapis.com", "compute.googleapis.com"], api) || contains(local.identidades[nombre], api))
        ]
      ]
    ]))
    error_message = "Cada servicio de servicios_cmek debe tener sus APIs activas y su agente creado antes de la segunda pasada de 2-security."
  }
}

run "apis_de_servicios_de_ia" {
  command = plan

  assert {
    condition     = alltrue([for api in ["modelarmor.googleapis.com", "storage.googleapis.com", "bigquery.googleapis.com", "aiplatform.googleapis.com", "artifactregistry.googleapis.com"] : contains(local.proyectos["ai-platform"].apis, api)])
    error_message = "ai-platform debe activar las APIs de Model Armor, Storage, BigQuery, Vertex AI y Artifact Registry."
  }

  assert {
    condition     = alltrue([for api in ["aiplatform.googleapis.com", "artifactregistry.googleapis.com"] : contains(local.identidades["ai-platform"], api)])
    error_message = "Deben crearse los agentes de Vertex AI y Artifact Registry para los permisos CMEK."
  }
}

run "mlops_con_llaves_de_la_region" {
  command = plan

  assert {
    condition = local.mlops == {
      llave_artifactregistry = var.llaves_cmek["us-central1"]["artifactregistry"]
      llave_storage          = var.llaves_cmek["us-central1"]["storage"]
      llave_aiplatform       = var.llaves_cmek["us-central1"]["aiplatform"]
    }
    error_message = "MLOps debe usar las llaves artifactregistry, storage y aiplatform de la región principal."
  }
}

run "servicios_de_ia_en_region_alterna" {
  command = plan

  variables {
    region = "us-east4"
  }

  assert {
    condition     = local.mlops.llave_aiplatform == var.llaves_cmek["us-east4"]["aiplatform"] && local.mlops.llave_artifactregistry == var.llaves_cmek["us-east4"]["artifactregistry"]
    error_message = "Con region = us-east4, MLOps debe usar las llaves de us-east4."
  }

  assert {
    condition     = local.guardrails.llave_bigquery == var.llaves_cmek["us-east4"]["bigquery"]
    error_message = "Con region = us-east4, el registro de peticiones debe usar la llave bigquery de us-east4."
  }
}

run "guardrails_por_defecto" {
  command = plan

  assert {
    condition     = local.guardrails.dias_retencion == 90
    error_message = "El registro de peticiones debe guardarse 90 días por defecto."
  }

  assert {
    condition     = local.guardrails.carpeta == "folders/555555555555"
    error_message = "El piso de Model Armor debe aplicarse sobre la carpeta ai-sandbox."
  }

  assert {
    condition     = local.guardrails.llave_bigquery == var.llaves_cmek["us-central1"]["bigquery"]
    error_message = "El registro de peticiones debe usar la llave bigquery de la región principal."
  }
}

run "retencion_configurable" {
  command = plan

  variables {
    prompt_log_retention_days = 30
  }

  assert {
    condition     = local.guardrails.dias_retencion == 30
    error_message = "prompt_log_retention_days debe llegar al módulo de guardrails."
  }
}

run "retencion_invalida_falla" {
  command = plan

  variables {
    prompt_log_retention_days = 0
  }

  expect_failures = [var.prompt_log_retention_days]
}

run "contrato_de_salidas" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = toset(keys(output.proyectos)) == toset(["ai-platform", "ai-data"]) && alltrue([for p in values(output.proyectos) : toset(keys(p)) == toset(["id", "numero", "servicios_cmek"])])
    error_message = "proyectos debe tener la forma { ai-platform, ai-data } => { id, numero, servicios_cmek }."
  }

  assert {
    condition     = output.proyectos["ai-data"].id == "redesaura-ai-data"
    error_message = "proyectos[\"ai-data\"].id debe ser el ID del proyecto."
  }

  assert {
    condition     = output.proyectos["ai-platform"].numero != null && output.proyectos["ai-data"].numero != null
    error_message = "proyectos debe incluir los números para proyectos_ia de 2-security."
  }

  assert {
    condition = (
      output.lago_datos.proyecto == "redesaura-ai-data" &&
      output.lago_datos.buckets["raw"] == "redesaura-ai-data-lago-raw" && output.lago_datos.buckets["curated"] == "redesaura-ai-data-lago-curated" &&
      keys(output.lago_datos.datasets) == ["curated"]
    )
    error_message = "lago_datos debe exponer los buckets de raw y curated y solo el dataset curated."
  }

  assert {
    condition     = toset(keys(output.gke)) == toset(["nombre", "region", "ubicacion", "id"]) && output.gke.nombre == "redesaura-gke-gpu"
    error_message = "gke debe tener la forma { nombre, region, ubicacion, id }."
  }

  assert {
    condition     = toset(keys(output.repositorios)) == toset(["docker", "kfp"]) && output.repositorios["docker"] != null
    error_message = "repositorios debe tener la forma formato => ID, con docker y kfp."
  }

  assert {
    condition     = output.urls_repositorios["docker"] == "us-central1-docker.pkg.dev/redesaura-ai-platform/redesaura-mlops-docker"
    error_message = "urls_repositorios debe dar la dirección del repositorio docker para las imágenes de agentes."
  }

  assert {
    condition = toset(keys(output.vertex)) == toset([
      "metadata_store", "feature_store", "bucket_pipelines", "cuenta_pipelines",
      "plantilla_model_armor", "piso_model_armor", "dataset_registro", "prefijo_tabla_registro",
    ])
    error_message = "vertex debe exponer metadata store, feature store, pipelines, Model Armor y registro de peticiones."
  }

  assert {
    condition     = output.vertex.prefijo_tabla_registro == "bq://redesaura-ai-platform.redesaura_guardrails_registro"
    error_message = "prefijo_tabla_registro debe ser bq://<ai-platform>.<dataset>, sin tabla: Vertex AI crea la de cada endpoint."
  }

  assert {
    condition     = output.vertex.plantilla_model_armor != null && output.vertex.bucket_pipelines == "redesaura-mlops-pipelines" && output.vertex.feature_store == null
    error_message = "vertex debe incluir la plantilla de Model Armor y el bucket de pipelines, sin tienda de Feature Store (no admite CMEK)."
  }

  assert {
    condition     = toset(keys(output.cost_guard)) == toset(["topico", "funcion", "cuenta_funcion"]) && output.cost_guard.topico == "projects/redesaura-ai-platform/topics/redesaura-cost-guard-avisos"
    error_message = "cost_guard debe tener la forma { topico, funcion, cuenta_funcion } con el ID completo del tópico."
  }

  assert {
    condition     = toset(keys(output.observabilidad)) == toset(["tablero", "alerta_gpu_ociosa", "slo", "vista_costos"]) && alltrue([for k, v in output.observabilidad : v != null if k != "vista_costos"])
    error_message = "observabilidad debe exponer el tablero, la alerta de GPU ociosa, el SLO y la vista de costos."
  }
}

run "cost_guard_con_llaves_de_la_region" {
  command = plan

  assert {
    condition = local.cost_guard == {
      llave_pubsub           = var.llaves_cmek["us-central1"]["pubsub"]
      llave_storage          = var.llaves_cmek["us-central1"]["storage"]
      llave_artifactregistry = var.llaves_cmek["us-central1"]["artifactregistry"]
    }
    error_message = "cost-guard debe cifrar el tópico, el código y la imagen con las llaves pubsub, storage y artifactregistry de la región principal."
  }

  assert {
    condition     = alltrue([for api in ["cloudfunctions.googleapis.com", "cloudbuild.googleapis.com", "run.googleapis.com", "eventarc.googleapis.com", "pubsub.googleapis.com", "monitoring.googleapis.com"] : contains(local.proyectos["ai-platform"].apis, api)])
    error_message = "ai-platform debe activar las APIs de la función de cost-guard y de Cloud Monitoring."
  }

  assert {
    condition     = alltrue([for api in ["cloudfunctions.googleapis.com", "run.googleapis.com"] : contains(local.identidades["ai-platform"], api)])
    error_message = "Los agentes de Cloud Functions y Cloud Run deben existir antes de que 2-security les dé la llave artifactregistry."
  }
}

run "vista_de_costos_en_la_region_de_facturacion" {
  command = plan

  variables {
    region = "us-east4"
  }

  assert {
    condition     = local.observabilidad == { region = "us-central1", llave_bigquery = var.llaves_cmek["us-central1"]["bigquery"] }
    error_message = "La vista de costos debe crearse en la región del dataset de facturación, con su llave bigquery, aunque la plataforma esté en us-east4."
  }

  assert {
    condition     = local.cost_guard.llave_pubsub == var.llaves_cmek["us-east4"]["pubsub"]
    error_message = "cost-guard sigue la región principal."
  }
}

run "sin_exportacion_no_hay_vista_de_costos" {
  command = plan

  assert {
    condition     = output.observabilidad.vista_costos == null
    error_message = "Sin la tabla de la exportación de facturación no se debe crear la vista de costos."
  }
}

run "vista_de_costos_activada" {
  command = apply

  variables {
    crear_vista_costos = true
  }

  assert {
    condition     = output.observabilidad.vista_costos != null
    error_message = "Con crear_vista_costos la etapa debe crear la vista de costos."
  }
}

run "sin_llave_pubsub_falla" {
  command = plan

  variables {
    llaves_cmek = {
      us-central1 = {
        storage          = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/storage"
        bigquery         = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/bigquery"
        compute          = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/compute"
        aiplatform       = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/aiplatform"
        artifactregistry = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/artifactregistry"
      }
    }
  }

  expect_failures = [var.llaves_cmek]
}

run "dataset_facturacion_invalido_falla" {
  command = plan

  variables {
    dataset_facturacion = "facturacion"
  }

  expect_failures = [var.dataset_facturacion]
}

run "sandboxes_solo_en_recursos_puntuales" {
  command = plan

  variables {
    cuenta_sandboxes = "sa-5-sandboxes@redesaura-seed.iam.gserviceaccount.com"
  }

  assert {
    condition     = google_pubsub_topic_iam_member.sandboxes_cost_guard[0].topic == "projects/redesaura-ai-platform/topics/redesaura-cost-guard-avisos" && google_pubsub_topic_iam_member.sandboxes_cost_guard[0].condition[0].expression == "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/pubsub.publisher'])"
    error_message = "En el tópico de cost-guard, sa-5-sandboxes solo debe poder dar pubsub.publisher."
  }

  assert {
    condition     = google_storage_bucket_iam_member.sandboxes_curated[0].bucket == "redesaura-ai-data-lago-curated" && google_storage_bucket_iam_member.sandboxes_curated[0].condition[0].expression == "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/storage.objectViewer'])"
    error_message = "En el bucket curated (nunca raw), sa-5-sandboxes solo debe poder dar storage.objectViewer."
  }

  assert {
    condition     = toset(keys(google_artifact_registry_repository_iam_member.sandboxes)) == toset(["docker", "kfp"]) && alltrue([for m in google_artifact_registry_repository_iam_member.sandboxes : m.condition[0].expression == "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/artifactregistry.reader'])"])
    error_message = "En los repositorios docker y kfp, sa-5-sandboxes solo debe poder dar artifactregistry.reader."
  }

  assert {
    condition = alltrue([
      for k, c in google_project_iam_custom_role.concesor_sandboxes : length(c.permissions) == 3 && alltrue([
        for p in c.permissions : endswith(p, ".get") || endswith(p, ".getIamPolicy") || endswith(p, ".setIamPolicy")
      ])
    ])
    error_message = "Los roles concesores solo deben leer el recurso y su política de IAM y cambiarla."
  }

  assert {
    condition     = google_project_iam_custom_role.concesor_sandboxes["curated"].project == "redesaura-ai-data" && google_project_iam_custom_role.concesor_sandboxes["repositorios"].project == "redesaura-ai-platform"
    error_message = "Cada rol concesor debe vivir en el proyecto de su recurso."
  }

  assert {
    condition     = google_project_iam_member.sandboxes_metricas[0].role == "roles/monitoring.metricsScopesAdmin" && google_project_iam_member.sandboxes_metricas[0].project == "redesaura-ai-platform"
    error_message = "sa-5-sandboxes debe poder agregar sandboxes al alcance de métricas de ai-platform."
  }

  assert {
    condition     = google_project_iam_member.sandboxes_gke[0].role == "roles/resourcemanager.projectIamAdmin" && google_project_iam_member.sandboxes_gke[0].condition[0].expression == "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/container.clusterViewer'])"
    error_message = "En ai-platform, sa-5-sandboxes solo debe poder dar container.clusterViewer."
  }
}

run "sin_cuenta_de_sandboxes_no_hay_permisos" {
  command = plan

  assert {
    condition = (
      length(google_project_iam_custom_role.concesor_sandboxes) + length(google_pubsub_topic_iam_member.sandboxes_cost_guard) +
      length(google_project_iam_member.sandboxes_metricas) + length(google_project_iam_member.sandboxes_gke) +
      length(google_storage_bucket_iam_member.sandboxes_curated) + length(google_artifact_registry_repository_iam_member.sandboxes)
    ) == 0
    error_message = "Sin cuenta_sandboxes no debe darse ningún permiso."
  }
}

run "cuenta_de_sandboxes_invalida_falla" {
  command = plan

  variables {
    cuenta_sandboxes = "sandboxes@gmail.com"
  }

  expect_failures = [var.cuenta_sandboxes]
}

run "grupos_gke_despliegan_en_el_cluster" {
  command = plan

  variables {
    grupos_gke = ["group:ml@redesaura.com"]
  }

  assert {
    condition     = google_project_iam_member.gke_developer["group:ml@redesaura.com"].role == "roles/container.developer" && google_project_iam_member.gke_developer["group:ml@redesaura.com"].project == "redesaura-ai-platform"
    error_message = "Los grupos de grupos_gke deben recibir container.developer en ai-platform."
  }
}

run "grupo_gke_sin_prefijo_falla" {
  command = plan

  variables {
    grupos_gke = ["ml@redesaura.com"]
  }

  expect_failures = [var.grupos_gke]
}

run "carpeta_invalida_falla" {
  command = plan

  variables {
    carpeta_ai_sandbox = "555555555555"
  }

  expect_failures = [var.carpeta_ai_sandbox]
}

run "facturacion_invalida_falla" {
  command = plan

  variables {
    billing_account = "0123ab-4567cd"
  }

  expect_failures = [var.billing_account]
}

run "sin_llave_de_la_region_falla" {
  command = plan

  variables {
    llaves_cmek = {
      us-east4 = {
        storage  = "projects/redesaura-security/locations/us-east4/keyRings/redesaura-cmek/cryptoKeys/storage"
        bigquery = "projects/redesaura-security/locations/us-east4/keyRings/redesaura-cmek/cryptoKeys/bigquery"
        compute  = "projects/redesaura-security/locations/us-east4/keyRings/redesaura-cmek/cryptoKeys/compute"
      }
    }
  }

  expect_failures = [var.llaves_cmek]
}

run "sin_tag_de_sensibilidad_falla" {
  command = plan

  variables {
    valores_tags = { "sensibilidad/alta" = "tagValues/111" }
  }

  expect_failures = [var.valores_tags]
}

run "sin_subred_de_datos_falla" {
  command = plan

  variables {
    subredes = {}
  }

  expect_failures = [var.subredes]
}

run "pool_con_minimo_negativo_falla" {
  command = plan

  variables {
    gpu_node_pools = { l4 = { machine_type = "g2-standard-8", accelerator_type = "nvidia-l4", min = -1, max = 2 } }
  }

  expect_failures = [var.gpu_node_pools]
}

run "sin_llave_de_vertex_falla" {
  command = plan

  variables {
    llaves_cmek = {
      us-central1 = {
        storage  = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/storage"
        bigquery = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/bigquery"
        compute  = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/compute"
      }
    }
  }

  expect_failures = [var.llaves_cmek]
}

run "datos_dentro_de_ai_platform" {
  command = plan

  variables {
    proyecto_datos_separado    = false
    politica_borrado_proyectos = "DELETE"
  }

  assert {
    condition     = keys(module.proyecto) == ["ai-platform"]
    error_message = "Sin proyecto de datos aparte solo debe existir ai-platform."
  }

  assert {
    condition     = alltrue([for a in ["dlp.googleapis.com", "aiplatform.googleapis.com"] : contains(local.proyectos["ai-platform"].apis, a)]) && contains(local.proyectos["ai-platform"].subredes, "snet-ai-data-usc1")
    error_message = "ai-platform debe sumar las APIs, identidades y subredes de ai-data."
  }

  assert {
    condition     = output.lago_datos.proyecto == "redesaura-ai-platform"
    error_message = "El lago de datos debe vivir en ai-platform."
  }
}
