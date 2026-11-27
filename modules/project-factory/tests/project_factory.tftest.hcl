mock_provider "google" {
  mock_resource "google_project" {
    defaults = {
      number = "123456789012"
    }
  }

  mock_data "google_storage_project_service_account" {
    defaults = {
      email_address = "service-123456789012@gs-project-accounts.iam.gserviceaccount.com"
    }
  }

  mock_data "google_bigquery_default_service_account" {
    defaults = {
      email = "bq-123456789012@bigquery-encryption.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google-beta" {
  mock_resource "google_project_service_identity" {
    defaults = {
      email = "service-123456789012@gcp-sa-aiplatform.iam.gserviceaccount.com"
    }
  }
}

variables {
  project_id      = "redesaura-ai-platform"
  carpeta         = "folders/555555555555"
  billing_account = "ABCDEF-012345-6789AB"
  apis            = ["compute.googleapis.com", "storage.googleapis.com", "aiplatform.googleapis.com"]
  identidades     = ["storage.googleapis.com", "aiplatform.googleapis.com"]
  contacto_cuotas = "plataforma-cuotas@empresa.com"

  etiquetas = {
    team        = "plataforma"
    owner       = "equipo-plataforma"
    cost_center = "cc-ia"
    expires     = "2027-12-31"
    managed_by  = "terraform"
  }
}

run "proyecto_sin_red_default_y_con_etiquetas" {
  command = plan

  assert {
    condition     = google_project.proyecto.auto_create_network == false
    error_message = "El proyecto no debe crear la red default."
  }

  assert {
    condition     = google_project.proyecto.folder_id == "folders/555555555555" && google_project.proyecto.name == "redesaura-ai-platform"
    error_message = "El proyecto debe quedar en la carpeta y usar project_id como nombre por defecto."
  }

  assert {
    condition     = google_project.proyecto.labels["managed_by"] == "terraform" && length(google_project.proyecto.labels) == 5
    error_message = "El proyecto debe llevar las etiquetas obligatorias."
  }

  assert {
    condition     = alltrue([for a in google_project_service.api : a.disable_on_destroy == false]) && length(google_project_service.api) == 3
    error_message = "Se activa cada API sin desactivarla al destruir."
  }
}

run "politica_borrado_explicita" {
  command = plan

  variables {
    politica_borrado = "DELETE"
  }

  assert {
    condition     = google_project.proyecto.deletion_policy == "DELETE"
    error_message = "politica_borrado debe pasar a deletion_policy."
  }
}

run "politica_borrado_default_prevent" {
  command = plan

  assert {
    condition     = google_project.proyecto.deletion_policy == "PREVENT"
    error_message = "La política de borrado por defecto debe ser PREVENT."
  }
}

run "sin_host_no_hay_shared_vpc" {
  command = plan

  assert {
    condition     = length(google_compute_shared_vpc_service_project.servicio) == 0
    error_message = "Sin proyecto_host no se conecta a la Shared VPC."
  }

  assert {
    condition     = length(google_compute_subnetwork_iam_member.usuario_red) == 0 && length(google_project_iam_member.gke_host) == 0
    error_message = "Sin proyecto_host no se otorgan permisos de red."
  }
}

run "con_host_sin_gke" {
  command = apply # con mock es simulado, no crea nada

  variables {
    proyecto_host = "redesaura-net-hub"
    subredes = {
      snet-ai-platform-usc1 = "projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-ai-platform-usc1"
      snet-ai-platform-use4 = "https://www.googleapis.com/compute/v1/projects/redesaura-net-hub/regions/us-east4/subnetworks/snet-ai-platform-use4"
    }
  }

  assert {
    condition     = google_compute_shared_vpc_service_project.servicio[0].host_project == "redesaura-net-hub"
    error_message = "El proyecto debe conectarse al host de Shared VPC."
  }

  assert {
    condition     = length(google_compute_subnetwork_iam_member.usuario_red) == 2
    error_message = "Sin GKE solo la cuenta de APIs de Google recibe networkUser, una vez por subred."
  }

  assert {
    condition = alltrue([for m in google_compute_subnetwork_iam_member.usuario_red :
      m.role == "roles/compute.networkUser" && m.member == "serviceAccount:123456789012@cloudservices.gserviceaccount.com"
    ])
    error_message = "networkUser debe ir a <número>@cloudservices.gserviceaccount.com."
  }

  assert {
    condition     = google_compute_subnetwork_iam_member.usuario_red["snet-ai-platform-use4/apis"].subnetwork == "projects/redesaura-net-hub/regions/us-east4/subnetworks/snet-ai-platform-use4"
    error_message = "Un self_link debe normalizarse al id de la subred."
  }

  assert {
    condition     = length(google_project_iam_member.gke_host) == 0
    error_message = "Sin la API de GKE no se otorga hostServiceAgentUser."
  }
}

run "con_host_y_gke" {
  command = apply # con mock es simulado, no crea nada

  variables {
    apis          = ["compute.googleapis.com", "container.googleapis.com"]
    identidades   = ["container.googleapis.com"]
    proyecto_host = "redesaura-net-hub"
    subredes = {
      snet-ai-platform-usc1 = "projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-ai-platform-usc1"
    }
  }

  assert {
    condition     = google_compute_subnetwork_iam_member.usuario_red["snet-ai-platform-usc1/gke"].member == "serviceAccount:service-123456789012@container-engine-robot.iam.gserviceaccount.com"
    error_message = "El agente de GKE debe recibir networkUser en cada subred."
  }

  assert {
    condition     = length(google_compute_subnetwork_iam_member.usuario_red) == 2
    error_message = "Con GKE, la cuenta de APIs y el agente de GKE reciben networkUser."
  }

  assert {
    condition = (
      google_project_iam_member.gke_host[0].project == "redesaura-net-hub" &&
      google_project_iam_member.gke_host[0].role == "roles/container.hostServiceAgentUser" &&
      google_project_iam_member.gke_host[0].member == "serviceAccount:service-123456789012@container-engine-robot.iam.gserviceaccount.com"
    )
    error_message = "El agente de GKE debe recibir hostServiceAgentUser en el proyecto host."
  }
}

run "host_sin_api_compute_falla" {
  command = plan

  variables {
    apis          = ["storage.googleapis.com"]
    identidades   = []
    proyecto_host = "redesaura-net-hub"
  }

  expect_failures = [google_compute_shared_vpc_service_project.servicio]
}

run "agentes_de_los_servicios_pedidos" {
  command = apply # con mock es simulado, no crea nada

  variables {
    apis        = ["storage.googleapis.com", "bigquery.googleapis.com", "aiplatform.googleapis.com", "pubsub.googleapis.com"]
    identidades = ["storage.googleapis.com", "aiplatform.googleapis.com"]
  }

  assert {
    condition     = keys(google_project_service_identity.agente) == ["aiplatform.googleapis.com"]
    error_message = "Storage y BigQuery no deben usar google_project_service_identity."
  }

  assert {
    condition     = toset(keys(output.agentes)) == toset(["aiplatform.googleapis.com", "storage.googleapis.com", "bigquery.googleapis.com"])
    error_message = "agentes debe incluir los servicios de identidades y storage y bigquery cuando sus APIs están activas."
  }

  assert {
    condition     = output.agentes["storage.googleapis.com"] == "service-123456789012@gs-project-accounts.iam.gserviceaccount.com"
    error_message = "El agente de Storage debe salir del data source de Storage."
  }

  assert {
    condition     = output.numero == "123456789012" && output.project_id == "redesaura-ai-platform"
    error_message = "Las salidas project_id y numero deben venir del proyecto."
  }
}

run "falta_etiqueta_falla" {
  command = plan

  variables {
    etiquetas = {
      team        = "plataforma"
      owner       = "equipo-plataforma"
      cost_center = "cc-ia"
      managed_by  = "terraform"
    }
  }

  expect_failures = [var.etiquetas]
}

run "project_id_invalido_falla" {
  command = plan

  variables {
    project_id = "Redesaura-ai-"
  }

  expect_failures = [var.project_id]
}

run "project_id_largo_falla" {
  command = plan

  variables {
    project_id = "redesaura-aisbx-equipo-demasiado-largo"
  }

  expect_failures = [var.project_id]
}

run "carpeta_invalida_falla" {
  command = plan

  variables {
    carpeta = "555555555555"
  }

  expect_failures = [var.carpeta]
}

run "billing_invalido_falla" {
  command = plan

  variables {
    billing_account = "abc-123"
  }

  expect_failures = [var.billing_account]
}

run "identidad_sin_api_falla" {
  command = plan

  variables {
    identidades = ["dlp.googleapis.com"]
  }

  expect_failures = [var.identidades]
}

run "politica_borrado_invalida_falla" {
  command = plan

  variables {
    politica_borrado = "KEEP"
  }

  expect_failures = [var.politica_borrado]
}

run "subredes_sin_host_falla" {
  command = plan

  variables {
    subredes = {
      snet-ai-data-usc1 = "projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-ai-data-usc1"
    }
  }

  expect_failures = [var.subredes]
}

run "sin_cuotas_gpu_no_crea_preferencias" {
  command = plan

  assert {
    condition     = length(google_cloud_quotas_quota_preference.gpu) == 0 && length(google_cloud_quotas_quota_preference.gpu_global) == 0
    error_message = "Sin cuotas_gpu no se crean preferencias de cuota."
  }
}

run "cuotas_gpu_por_familia_y_tipo" {
  command = plan

  variables {
    apis        = ["compute.googleapis.com", "cloudquotas.googleapis.com"]
    identidades = []
    cuotas_gpu  = { nvidia-l4 = 4, nvidia-a100 = 1 }
  }

  assert {
    condition     = toset(keys(google_cloud_quotas_quota_preference.gpu)) == toset(["nvidia-l4/demanda", "nvidia-l4/spot", "nvidia-a100/demanda", "nvidia-a100/spot"])
    error_message = "Cada familia debe limitar la cuota bajo demanda y la de Spot."
  }

  assert {
    condition = alltrue([for c in google_cloud_quotas_quota_preference.gpu :
      c.service == "compute.googleapis.com" && c.parent == "projects/redesaura-ai-platform" && c.dimensions["region"] == "us-central1"
    ])
    error_message = "Las cuotas son de Compute Engine, en el proyecto y la región."
  }

  assert {
    condition = (
      google_cloud_quotas_quota_preference.gpu["nvidia-l4/demanda"].quota_id == "GPUS-PER-GPU-FAMILY-per-project-region" &&
      google_cloud_quotas_quota_preference.gpu["nvidia-l4/spot"].quota_id == "PREEMPTIBLE-GPUS-PER-GPU-FAMILY-per-project-region"
    )
    error_message = "La cuota bajo demanda y la de Spot usan quota_id distintos."
  }

  assert {
    condition = (
      google_cloud_quotas_quota_preference.gpu["nvidia-l4/demanda"].dimensions["gpu_family"] == "NVIDIA_L4" &&
      google_cloud_quotas_quota_preference.gpu["nvidia-a100/spot"].dimensions["gpu_family"] == "NVIDIA_A100"
    )
    error_message = "La dimensión gpu_family debe traducir la familia al nombre de Compute Engine."
  }

  assert {
    condition = (
      google_cloud_quotas_quota_preference.gpu["nvidia-l4/demanda"].quota_config[0].preferred_value == "4" &&
      google_cloud_quotas_quota_preference.gpu["nvidia-a100/demanda"].quota_config[0].preferred_value == "1"
    )
    error_message = "El valor preferido debe ser la cantidad pedida por familia."
  }
  assert {
    condition = (
      google_cloud_quotas_quota_preference.gpu_global[0].quota_id == "GPUS-ALL-REGIONS-per-project" &&
      google_cloud_quotas_quota_preference.gpu_global[0].service == "compute.googleapis.com" &&
      length(google_cloud_quotas_quota_preference.gpu_global[0].dimensions) == 0 &&
      google_cloud_quotas_quota_preference.gpu_global[0].quota_config[0].preferred_value == "5"
    )
    error_message = "La cuota global de GPU, sin dimensiones, debe ser la suma de las GPU bajo demanda (4 + 1)."
  }

  assert {
    condition     = alltrue([for c in concat(values(google_cloud_quotas_quota_preference.gpu), google_cloud_quotas_quota_preference.gpu_global) : c.contact_email == "plataforma-cuotas@empresa.com"])
    error_message = "Cada preferencia de cuota lleva el correo de contacto."
  }
}

run "cuotas_gpu_sin_contacto_falla" {
  command = plan

  variables {
    apis            = ["compute.googleapis.com", "cloudquotas.googleapis.com"]
    identidades     = []
    cuotas_gpu      = { nvidia-l4 = 4 }
    contacto_cuotas = null
  }

  expect_failures = [var.contacto_cuotas]
}

run "cuotas_gpu_en_region_alterna" {
  command = plan

  variables {
    apis        = ["compute.googleapis.com", "cloudquotas.googleapis.com"]
    identidades = []
    region      = "us-east4"
    cuotas_gpu  = { nvidia-h100 = 8 }
  }

  assert {
    condition     = google_cloud_quotas_quota_preference.gpu["nvidia-h100/demanda"].dimensions["region"] == "us-east4"
    error_message = "La cuota debe aplicarse en la región indicada."
  }
}

run "familia_gpu_desconocida_falla" {
  command = plan

  variables {
    apis        = ["compute.googleapis.com", "cloudquotas.googleapis.com"]
    identidades = []
    cuotas_gpu  = { nvidia-b200 = 1 }
  }

  expect_failures = [var.cuotas_gpu]
}

run "tpu_no_es_familia_gpu" {
  command = plan

  variables {
    apis        = ["compute.googleapis.com", "cloudquotas.googleapis.com"]
    identidades = []
    cuotas_gpu  = { tpu = 8 }
  }

  expect_failures = [var.cuotas_gpu]
}

run "cuota_gpu_no_entera_falla" {
  command = plan

  variables {
    apis        = ["compute.googleapis.com", "cloudquotas.googleapis.com"]
    identidades = []
    cuotas_gpu  = { nvidia-l4 = 1.5 }
  }

  expect_failures = [var.cuotas_gpu]
}

run "cuotas_gpu_sin_api_cloudquotas_falla" {
  command = plan

  variables {
    apis        = ["compute.googleapis.com"]
    identidades = []
    cuotas_gpu  = { nvidia-l4 = 4 }
  }

  expect_failures = [var.cuotas_gpu]
}

run "region_invalida_falla" {
  command = plan

  variables {
    region = "europe-west4"
  }

  expect_failures = [var.region]
}

run "con_host_workbench_y_tpu" {
  command = apply # con mock es simulado, no crea nada

  variables {
    apis          = ["compute.googleapis.com", "notebooks.googleapis.com", "tpu.googleapis.com"]
    identidades   = ["notebooks.googleapis.com", "tpu.googleapis.com"]
    proyecto_host = "redesaura-net-hub"
    subredes = {
      snet-aisbx-analitica-usc1 = "projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-aisbx-analitica-usc1"
    }
  }

  assert {
    condition     = length(google_compute_subnetwork_iam_member.usuario_red) == 3
    error_message = "La cuenta de APIs, el agente de Workbench y el de TPU reciben networkUser."
  }

  assert {
    condition = (
      google_compute_subnetwork_iam_member.usuario_red["snet-aisbx-analitica-usc1/notebooks"].member == "serviceAccount:service-123456789012@gcp-sa-notebooks.iam.gserviceaccount.com" &&
      google_compute_subnetwork_iam_member.usuario_red["snet-aisbx-analitica-usc1/notebooks"].role == "roles/compute.networkUser"
    )
    error_message = "El agente de Workbench debe recibir networkUser en cada subred."
  }

  assert {
    condition = (
      google_compute_subnetwork_iam_member.usuario_red["snet-aisbx-analitica-usc1/tpu"].member == "serviceAccount:service-123456789012@cloud-tpu.iam.gserviceaccount.com" &&
      google_compute_subnetwork_iam_member.usuario_red["snet-aisbx-analitica-usc1/tpu"].role == "roles/compute.networkUser"
    )
    error_message = "El agente de TPU debe recibir networkUser en cada subred."
  }

  assert {
    condition     = length(google_project_iam_member.gke_host) == 0
    error_message = "Sin la API de GKE no se otorga hostServiceAgentUser."
  }
}
