mock_provider "google" {
  mock_resource "google_project" {
    defaults = {
      number = "123456789012"
    }
  }

  mock_resource "google_compute_subnetwork" {
    defaults = {
      id = "projects/redesaura-net-hub/regions/us-central1/subnetworks/redesaura-aisbx-prueba-snet-usc1"
    }
  }

  mock_resource "google_monitoring_notification_channel" {
    defaults = {
      id = "projects/redesaura-aisbx-prueba/notificationChannels/1234567890"
    }
  }

  mock_resource "google_service_account" {
    defaults = {
      email  = "sa-prueba@redesaura-aisbx-prueba.iam.gserviceaccount.com"
      member = "serviceAccount:sa-prueba@redesaura-aisbx-prueba.iam.gserviceaccount.com"
      name   = "projects/redesaura-aisbx-prueba/serviceAccounts/sa-prueba@redesaura-aisbx-prueba.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google-beta" {}

mock_provider "google" {
  alias = "cuota"
}

variables {
  prefijo_empresa    = "redesaura"
  proyecto_cuota     = "redesaura-seed"
  contacto_cuotas    = "plataforma-cuotas@empresa.com"
  carpeta_equipos    = "folders/666666666666"
  billing_account    = "0123AB-4567CD-89EF01"
  directorio_equipos = "tests/equipos/completo"

  roles_por_perfil = {
    cientifico_datos = ["roles/aiplatform.user", "roles/notebooks.admin"]
    ingeniero_ml     = ["roles/aiplatform.user", "roles/container.developer"]
    lider_equipo     = ["roles/browser", "roles/aiplatform.viewer"]
    revisor          = ["roles/browser"]
  }

  llaves_cmek = {
    us-central1 = {
      storage          = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/storage"
      bigquery         = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/bigquery"
      compute          = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/compute"
      aiplatform       = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/aiplatform"
      artifactregistry = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/artifactregistry"
      run              = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/run"
    }
  }

  perimetro_vpc_sc = "accessPolicies/123456789/servicePerimeters/redesaura_aisbx"
  proyecto_host    = "redesaura-net-hub"

  red_spoke = {
    nombre    = "redesaura-vpc-spoke"
    id        = "projects/redesaura-net-hub/global/networks/redesaura-vpc-spoke"
    self_link = "https://www.googleapis.com/compute/v1/projects/redesaura-net-hub/global/networks/redesaura-vpc-spoke"
  }

  bloque_sandboxes     = { us-central1 = "10.10.128.0/17", us-east4 = "10.20.128.0/17" }
  proyecto_ai_platform = "redesaura-ai-platform"

  lago_datos = {
    proyecto = "redesaura-ai-data"
    buckets  = { raw = "redesaura-ai-data-lago-raw", curated = "redesaura-ai-data-lago-curated" }
    datasets = { curated = "curated" }
  }

  repositorios = {
    docker = "projects/redesaura-ai-platform/locations/us-central1/repositories/redesaura-mlops-docker"
  }

  urls_repositorios = {
    docker = "us-central1-docker.pkg.dev/redesaura-ai-platform/redesaura-mlops-docker"
  }

  cost_guard = {
    topico = "projects/redesaura-ai-platform/topics/redesaura-cost-guard-avisos"
  }
}

run "proyecto_por_equipo" {
  command = plan

  assert {
    condition     = toset(keys(module.proyecto)) == toset(["alfa", "beta"])
    error_message = "Debe haber un proyecto por archivo de equipo."
  }

  # costo_vs_presupuesto.py suma el costo por ["<equipo>"] en la dirección de cada recurso
  assert {
    condition = alltrue([for llaves in [
      keys(google_compute_subnetwork.equipo),
      keys(google_compute_firewall.intra_equipo),
      keys(google_monitoring_monitored_project.sandbox),
      keys(module.presupuesto),
      keys(terraform_data.archivo_equipo),
    ] : toset(llaves) == toset(["alfa", "beta"])])
    error_message = "Dos equipos crean dos de cada recurso, con el nombre del equipo como llave."
  }

  assert {
    condition     = module.proyecto["alfa"].project_id == "redesaura-aisbx-alfa" && module.proyecto["beta"].project_id == "redesaura-aisbx-beta"
    error_message = "El ID de proyecto debe ser <prefijo>-aisbx-<equipo>."
  }

  assert {
    condition = local.sandboxes["alfa"].etiquetas == {
      team        = "alfa"
      owner       = "gcp-ai-alfa"
      cost_center = "ti-ia"
      expires     = "2027-06-30"
      managed_by  = "terraform"
    }
    error_message = "Las etiquetas deben salir del archivo, con expires como AAAA-MM-DD."
  }

  assert {
    condition     = output.sandboxes["beta"].expira == "2027-01-15" && output.sandboxes["alfa"].proyecto == "redesaura-aisbx-alfa"
    error_message = "La salida sandboxes debe traer proyecto y fecha de expiración."
  }
}

run "apis_y_cuotas_segun_servicios" {
  command = plan

  assert {
    condition     = alltrue([for a in ["notebooks.googleapis.com", "run.googleapis.com", "tpu.googleapis.com", "aiplatform.googleapis.com", "cloudquotas.googleapis.com"] : contains(local.sandboxes["alfa"].apis, a)])
    error_message = "alfa debe activar notebooks, run y tpu además de las APIs base."
  }

  assert {
    condition     = !anytrue([for a in ["notebooks.googleapis.com", "run.googleapis.com", "tpu.googleapis.com", "container.googleapis.com"] : contains(local.sandboxes["beta"].apis, a)])
    error_message = "beta no pide servicios y no debe activar sus APIs."
  }

  assert {
    condition     = toset(keys(module.proyecto["alfa"].cuotas_gpu)) == toset(["nvidia-l4/demanda", "nvidia-l4/spot", "todas/demanda"])
    error_message = "Las cuotas de GPU salen de gpu_quota sin la llave tpu, más la cuota global de GPU."
  }

  assert {
    condition     = length(module.proyecto["beta"].cuotas_gpu) == 0
    error_message = "Un equipo sin gpu_quota no pide cuotas."
  }
}

run "subred_y_firewall" {
  command = plan

  assert {
    condition     = google_compute_subnetwork.equipo["alfa"].ip_cidr_range == "10.10.140.0/22" && google_compute_subnetwork.equipo["beta"].ip_cidr_range == "10.10.252.0/22"
    error_message = "La subred debe ser el /22 número subnet_index del bloque."
  }

  assert {
    condition     = google_compute_subnetwork.equipo["alfa"].private_ip_google_access && google_compute_subnetwork.equipo["alfa"].log_config[0].metadata == "INCLUDE_ALL_METADATA"
    error_message = "La subred debe tener Private Google Access y flow logs."
  }

  assert {
    condition     = google_compute_subnetwork.equipo["alfa"].project == "redesaura-net-hub" && google_compute_subnetwork.equipo["alfa"].network == "projects/redesaura-net-hub/global/networks/redesaura-vpc-spoke"
    error_message = "La subred debe vivir en la spoke del proyecto host."
  }

  assert {
    condition     = alltrue([for n, f in google_compute_firewall.intra_equipo : f.priority < 900 && f.source_ranges == toset([google_compute_subnetwork.equipo[n].ip_cidr_range]) && f.destination_ranges == toset([google_compute_subnetwork.equipo[n].ip_cidr_range])])
    error_message = "Cada equipo debe tener un allow de su /22 a su /22 con prioridad menor a 900."
  }
}

run "llaves_solo_de_servicios_activos" {
  command = plan

  assert {
    condition = toset(keys(google_kms_crypto_key_iam_member.cmek)) == toset([
      "alfa/storage/storage", "alfa/bigquery/bigquery", "alfa/compute/compute", "alfa/compute/notebooks", "alfa/aiplatform/aiplatform", "alfa/run/run",
      "beta/storage/storage", "beta/bigquery/bigquery", "beta/compute/compute", "beta/aiplatform/aiplatform",
    ])
    error_message = "Solo los agentes de las APIs activas de cada sandbox reciben permiso sobre las llaves."
  }

  assert {
    condition     = google_kms_crypto_key_iam_member.cmek["alfa/run/run"].crypto_key_id == "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/run"
    error_message = "El agente de Cloud Run debe recibir la llave run."
  }

  assert {
    condition     = alltrue([for p in google_kms_crypto_key_iam_member.cmek : p.role == "roles/cloudkms.cryptoKeyEncrypterDecrypter"])
    error_message = "El único rol sobre las llaves es cryptoKeyEncrypterDecrypter."
  }
}

run "presupuesto_y_perimetro" {
  command = plan

  assert {
    condition     = local.presupuestos["alfa"].monto_usd == 5000 && local.presupuestos["beta"].monto_usd == 2000
    error_message = "El presupuesto sale de monthly_budget_usd, con default_sandbox_budget_usd si falta."
  }

  assert {
    condition     = alltrue([for p in values(local.presupuestos) : p.topico == "projects/redesaura-ai-platform/topics/redesaura-cost-guard-avisos"]) && toset(keys(module.presupuesto)) == toset(["alfa", "beta"])
    error_message = "Cada sandbox tiene un presupuesto que publica en el tópico de cost-guard."
  }

  assert {
    condition     = module.presupuesto["alfa"].nombre_visible == "presupuesto redesaura-aisbx-alfa"
    error_message = "El nombre del presupuesto debe terminar con el ID del proyecto."
  }

  assert {
    condition = alltrue([for n in ["alfa", "beta"] :
      google_monitoring_notification_channel.presupuesto[n].project == "redesaura-aisbx-${n}" &&
      google_monitoring_notification_channel.presupuesto[n].type == "email" &&
      google_monitoring_notification_channel.presupuesto[n].labels["email_address"] == "gcp-ai-${n}@empresa.com"
    ])
    error_message = "Cada sandbox tiene un canal de correo a su owner_group en su propio proyecto para los avisos del presupuesto."
  }

  assert {
    condition     = toset(keys(google_access_context_manager_service_perimeter_resource.sandbox)) == toset(["alfa", "beta"]) && length(google_access_context_manager_service_perimeter_dry_run_resource.sandbox) == 0
    error_message = "Cada sandbox entra al perímetro aplicado."
  }

  assert {
    condition     = alltrue([for r in google_access_context_manager_service_perimeter_resource.sandbox : r.perimeter_name == "accessPolicies/123456789/servicePerimeters/redesaura_aisbx"])
    error_message = "Los proyectos se agregan al perímetro de 2-security."
  }

  assert {
    condition     = google_monitoring_monitored_project.sandbox["alfa"].metrics_scope == "locations/global/metricsScopes/redesaura-ai-platform"
    error_message = "El sandbox debe estar en el alcance de métricas de ai-platform."
  }
}

run "perimetro_en_modo_prueba" {
  command = plan

  variables {
    vpc_sc_modo_prueba = true
  }

  assert {
    condition     = length(google_access_context_manager_service_perimeter_resource.sandbox) == 0 && toset(keys(google_access_context_manager_service_perimeter_dry_run_resource.sandbox)) == toset(["alfa", "beta"])
    error_message = "En modo prueba los proyectos van a la configuración dry-run."
  }
}

run "acceso_a_datos_solo_curated" {
  command = plan

  assert {
    condition     = alltrue([for k, b in google_storage_bucket_iam_member.curated : b.bucket == "redesaura-ai-data-lago-curated" && b.role == "roles/storage.objectViewer"])
    error_message = "data_access solo da lectura sobre el bucket curated."
  }

  assert {
    condition     = strcontains(google_storage_bucket_iam_member.curated["alfa/curated/ventas/gcp-ai-alfa-ds@empresa.com"].condition[0].expression, "projects/_/buckets/redesaura-ai-data-lago-curated/objects/ventas/")
    error_message = "La lectura debe estar condicionada al prefijo de la ruta."
  }

  assert {
    condition = toset([for k, b in google_storage_bucket_iam_member.curated : k if startswith(k, "alfa/curated/ventas/")]) == toset([
      "alfa/curated/ventas/gcp-ai-alfa@empresa.com",
      "alfa/curated/ventas/gcp-ai-alfa-ds@empresa.com",
      "alfa/curated/ventas/gcp-ai-alfa-ml@empresa.com",
      "alfa/curated/ventas/sa-workbench",
      "alfa/curated/ventas/sa-entrenamiento",
    ])
    error_message = "Leen curated el líder, científicos de datos, ingenieros ML y las cuentas de Workbench y entrenamiento; el revisor no."
  }

  assert {
    condition     = local.equipos["alfa"].data_approval == "DATOS-77" && local.equipos["beta"].data_approval == ""
    error_message = "data_approval (aprobación de datos sensibles que exige la política) se acepta en el archivo de equipo."
  }

  assert {
    condition     = length([for k in keys(google_storage_bucket_iam_member.curated) : k if startswith(k, "beta/")]) == 0
    error_message = "Un equipo sin data_access no recibe acceso a curated."
  }

  assert {
    condition     = alltrue([for d in google_bigquery_dataset_iam_member.registro : d.project != "redesaura-ai-data"])
    error_message = "Ningún sandbox recibe permisos sobre datasets del lago: curated se lee por prefijo en el bucket."
  }
}

run "iam_por_perfil" {
  command = plan

  assert {
    condition     = google_project_iam_member.perfil["alfa/lider_equipo/gcp-ai-alfa@empresa.com/roles/browser"].member == "group:gcp-ai-alfa@empresa.com"
    error_message = "owner_group recibe los roles de lider_equipo."
  }

  assert {
    condition     = contains(keys(google_project_iam_member.perfil), "alfa/ingeniero_ml/gcp-ai-alfa-ml@empresa.com/roles/container.developer") && contains(keys(google_project_iam_member.perfil), "alfa/revisor/gcp-ai-alfa-rev@empresa.com/roles/browser")
    error_message = "Cada grupo recibe los roles de su perfil."
  }

  assert {
    condition     = keys(google_project_iam_member.gke_compartido) == ["alfa/gcp-ai-alfa-ml@empresa.com"] && google_project_iam_member.gke_compartido["alfa/gcp-ai-alfa-ml@empresa.com"].project == "redesaura-ai-platform" && google_project_iam_member.gke_compartido["alfa/gcp-ai-alfa-ml@empresa.com"].role == "roles/container.clusterViewer"
    error_message = "Con gke-gpu los ingenieros ML solo ven el clúster compartido; su namespace se da con RBAC de Kubernetes."
  }

  assert {
    condition     = toset(keys(google_artifact_registry_repository_iam_member.lector)) == toset(["alfa/vertex", "alfa/run", "beta/vertex"]) && google_artifact_registry_repository_iam_member.lector["alfa/run"].repository == "redesaura-mlops-docker"
    error_message = "Los agentes de Vertex AI y Cloud Run leen el repositorio docker compartido."
  }

}

run "registro_de_peticiones_por_sandbox" {
  command = plan

  variables {
    lectores_registro = ["group:revisores-ia@empresa.com"]
  }

  assert {
    condition     = keys(google_bigquery_dataset.registro) == ["alfa"]
    error_message = "Solo los equipos con vertex-endpoints tienen dataset de registro."
  }

  assert {
    condition     = google_bigquery_dataset.registro["alfa"].project == "redesaura-aisbx-alfa" && google_bigquery_dataset.registro["alfa"].dataset_id == "redesaura_aisbx_alfa_registro"
    error_message = "El registro vive en el proyecto del sandbox, no en el dataset compartido."
  }

  assert {
    condition     = google_bigquery_dataset.registro["alfa"].default_encryption_configuration[0].kms_key_name == "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/bigquery" && google_bigquery_dataset.registro["alfa"].default_partition_expiration_ms == 7776000000
    error_message = "El dataset de registro usa la llave bigquery y borra cada partición a los 90 días."
  }

  assert {
    condition     = google_bigquery_dataset.registro["alfa"].labels["team"] == "alfa" && google_bigquery_dataset.registro["alfa"].labels["expires"] == "2027-06-30"
    error_message = "El dataset de registro lleva las etiquetas del equipo."
  }

  assert {
    condition     = toset(keys(google_bigquery_dataset_iam_member.registro)) == toset(["alfa/vertex", "alfa/group:revisores-ia@empresa.com"]) && google_bigquery_dataset_iam_member.registro["alfa/group:revisores-ia@empresa.com"].role == "roles/bigquery.dataViewer"
    error_message = "Solo el agente de Vertex AI del sandbox escribe el registro; plataforma lo lee si se pide."
  }

  assert {
    condition     = alltrue([for d in google_bigquery_dataset_iam_member.registro : d.project == "redesaura-aisbx-alfa"])
    error_message = "Ningún sandbox recibe permisos sobre datasets de registro de ai-platform."
  }
}

run "service_account_user_solo_en_cuentas_del_equipo" {
  command = plan

  assert {
    condition = toset(keys(google_service_account_iam_member.usuarios_cuentas)) == toset([
      "alfa/sa-workbench/gcp-ai-alfa-ds@empresa.com", "alfa/sa-workbench/gcp-ai-alfa-ml@empresa.com",
      "alfa/sa-entrenamiento/gcp-ai-alfa-ds@empresa.com", "alfa/sa-entrenamiento/gcp-ai-alfa-ml@empresa.com",
    ])
    error_message = "Científicos de datos e ingenieros ML usan solo las cuentas de Workbench y de entrenamiento de su equipo; el revisor y el líder no."
  }

  assert {
    condition     = alltrue([for m in google_service_account_iam_member.usuarios_cuentas : m.role == "roles/iam.serviceAccountUser" && contains(["group:gcp-ai-alfa-ds@empresa.com", "group:gcp-ai-alfa-ml@empresa.com"], m.member)])
    error_message = "serviceAccountUser se da solo a los grupos de científicos de datos e ingenieros ML del equipo."
  }

  assert {
    condition     = length([for k, m in google_project_iam_member.perfil : k if m.role == "roles/iam.serviceAccountUser"]) == 0
    error_message = "serviceAccountUser no se da sobre el proyecto."
  }
}

run "servicios_solo_si_se_piden" {
  command = plan

  assert {
    condition     = keys(module.workbench) == ["alfa"] && keys(module.vertex_training) == ["alfa"] && keys(module.vertex_endpoints) == ["alfa"] && keys(module.agents) == ["alfa"]
    error_message = "Cada servicio se crea solo para los equipos que lo piden."
  }

  assert {
    condition     = keys(module.tpu) == ["alfa"]
    error_message = "La TPU se crea solo con cuota y aprobación."
  }

  assert {
    condition = (
      contains(local.sandboxes["alfa"].apis, "aiplatform.googleapis.com") &&
      google_project_iam_member.perfil["alfa/cientifico_datos/gcp-ai-alfa-ds@empresa.com/roles/aiplatform.user"].project == "redesaura-aisbx-alfa" &&
      google_project_iam_member.perfil["alfa/ingeniero_ml/gcp-ai-alfa-ml@empresa.com/roles/aiplatform.user"].project == "redesaura-aisbx-alfa"
    )
    error_message = "vector-search no crea índices con Terraform (no admiten CMEK en el proveedor 6.50): el equipo los crea por la API con aiplatform activa y aiplatform.user."
  }

  assert {
    condition     = module.vertex_endpoints["alfa"].ip_psc == null
    error_message = "El lado consumidor de PSC del endpoint queda apagado al crear el sandbox."
  }
}

run "psc_desde_tfvars" {
  command = apply # con mock es simulado, no crea nada

  variables {
    adjuntos_psc_endpoints     = { alfa = "projects/tenant-vertex/regions/us-central1/serviceAttachments/endpoint-alfa" }
    adjuntos_psc_vector_search = { alfa = "projects/tenant-vs/regions/us-central1/serviceAttachments/indice-alfa" }
  }

  assert {
    condition     = output.sandboxes["alfa"].ip_psc_endpoint != null && output.sandboxes["beta"].ip_psc_endpoint == null
    error_message = "El adjunto del endpoint crea la IP de PSC solo del equipo indicado."
  }

  assert {
    condition     = keys(google_compute_forwarding_rule.psc_vector_search) == ["alfa"] && google_compute_forwarding_rule.psc_vector_search["alfa"].target == "projects/tenant-vs/regions/us-central1/serviceAttachments/indice-alfa"
    error_message = "La regla de PSC de Vector Search apunta al service attachment del equipo."
  }

  assert {
    condition = (
      google_compute_address.psc_vector_search["alfa"].project == "redesaura-aisbx-alfa" &&
      google_compute_address.psc_vector_search["alfa"].subnetwork == google_compute_subnetwork.equipo["alfa"].id &&
      google_compute_address.psc_vector_search["alfa"].address_type == "INTERNAL" &&
      google_compute_forwarding_rule.psc_vector_search["alfa"].network == "projects/redesaura-net-hub/global/networks/redesaura-vpc-spoke"
    )
    error_message = "La IP de PSC de Vector Search es interna, en la subred del equipo y desde su proyecto."
  }

  assert {
    condition     = output.sandboxes["alfa"].ip_psc_vector_search != null && output.sandboxes["beta"].ip_psc_vector_search == null
    error_message = "La salida sandboxes trae la IP de PSC de Vector Search."
  }
}

run "psc_para_equipo_sin_servicio_falla" {
  command = plan

  variables {
    adjuntos_psc_vector_search = { beta = "projects/tenant-vs/regions/us-central1/serviceAttachments/indice-beta" }
  }

  expect_failures = [terraform_data.adjuntos_psc]
}

run "psc_adjunto_mal_formado_falla" {
  command = plan

  variables {
    adjuntos_psc_endpoints = { alfa = "endpoint-alfa" }
  }

  expect_failures = [var.adjuntos_psc_endpoints]
}

run "imagen_inicial_del_agente_en_el_repositorio_compartido" {
  command = plan

  assert {
    condition     = local.imagen_agente_inicial == "us-central1-docker.pkg.dev/redesaura-ai-platform/redesaura-mlops-docker/agente-inicial:latest"
    error_message = "Sin imagen del equipo, el agente nace con agente-inicial del repositorio docker compartido, dentro del perímetro."
  }
}

run "tpu_sin_aprobacion_no_se_crea" {
  command = plan

  variables {
    directorio_equipos = "tests/equipos/tpu_sin_aprobacion"
  }

  assert {
    condition     = length(module.tpu) == 0 && !contains(local.sandboxes["gamma"].apis, "tpu.googleapis.com")
    error_message = "Sin accelerator_approval no se crea TPU ni se activa su API."
  }

  assert {
    condition     = keys(module.workbench) == ["gamma"]
    error_message = "Workbench se crea cuando está en allowed_services."
  }
}

run "equipos_reales" {
  command = plan

  variables {
    directorio_equipos = "teams"
  }

  assert {
    condition     = toset(keys(module.proyecto)) == toset([for f in fileset("teams", "*.yaml") : trimsuffix(f, ".yaml")]) && alltrue([for s in google_compute_subnetwork.equipo : endswith(s.ip_cidr_range, "/22")])
    error_message = "Cada archivo de teams/ da un proyecto y un /22; los de teams/inactivos/ no crean nada."
  }
}

run "subnet_index_repetido_falla" {
  command = plan

  variables {
    directorio_equipos = "tests/equipos/indice_repetido"
  }

  expect_failures = [terraform_data.archivo_equipo]
}

run "subnet_index_fuera_de_rango_falla" {
  command = plan

  variables {
    directorio_equipos = "tests/equipos/indice_fuera"
  }

  expect_failures = [terraform_data.archivo_equipo]
}

run "team_distinto_al_archivo_falla" {
  command = plan

  variables {
    directorio_equipos = "tests/equipos/nombre_distinto"
  }

  expect_failures = [terraform_data.archivo_equipo]
}

run "campos_faltantes_y_raw_fallan" {
  command = plan

  variables {
    directorio_equipos = "tests/equipos/sin_campos"
  }

  expect_failures = [terraform_data.archivo_equipo]
}

run "owner_group_en_mayusculas_falla" {
  command = plan

  variables {
    directorio_equipos = "tests/equipos/owner_mayusculas"
  }

  expect_failures = [terraform_data.archivo_equipo]
}

run "tamano_de_tpu_invalido_falla_aun_sin_aprobacion" {
  command = plan

  variables {
    directorio_equipos = "tests/equipos/tpu_tamano"
  }

  expect_failures = [terraform_data.archivo_equipo]
}

run "free_trial_sin_cloud_identity" {
  command = plan

  variables {
    miembro_unico_equipos    = "user:ana@gmail.com"
    solicitar_cuotas_gpu     = false
    maquina_workbench        = "e2-standard-2"
    disco_datos_workbench_gb = 20
  }

  assert {
    condition     = alltrue([for m in google_project_iam_member.perfil : m.member == "user:ana@gmail.com"])
    error_message = "Con miembro_unico_equipos, todos los perfiles van a ese miembro."
  }

  assert {
    condition     = google_monitoring_notification_channel.presupuesto["alfa"].labels.email_address == "ana@gmail.com"
    error_message = "El aviso de presupuesto va al correo de miembro_unico_equipos, sin prefijo."
  }

  assert {
    condition     = length(module.proyecto["alfa"].cuotas_gpu) == 0
    error_message = "Sin solicitar_cuotas_gpu no se piden cuotas de GPU."
  }
}

run "miembro_unico_sin_prefijo_falla" {
  command = plan

  variables {
    miembro_unico_equipos = "ana@gmail.com"
  }

  expect_failures = [var.miembro_unico_equipos]
}

run "piso_de_model_armor_por_sandbox" {
  command = plan

  assert {
    condition     = toset(keys(module.piso_model_armor)) == toset(keys(local.equipos))
    error_message = "Cada sandbox debe tener su piso de Model Armor conectado a Vertex AI."
  }
}
