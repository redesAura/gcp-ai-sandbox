mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      email = "redesaura-aisbx-analitica-sa@redesaura-aisbx-analitica.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google-beta" {}

variables {
  proyecto  = "redesaura-aisbx-analitica"
  nombre    = "redesaura-aisbx-analitica-agente"
  imagen    = "us-central1-docker.pkg.dev/redesaura-ai-platform/redesaura-mlops-docker/agente:v1"
  subred    = "projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-aisbx-analitica"
  llave_run = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/artifactregistry"

  invocadores = ["group:gcp-ai-analitica@empresa.com"]
  servicios_aprobados = [
    "projects/redesaura-ai-platform/locations/us-central1/services/api-inventario",
    "projects/redesaura-ai-data/locations/us-central1/services/api-ventas",
  ]

  etiquetas = {
    team        = "analitica"
    owner       = "gcp-ai-analitica"
    cost_center = "cc-ia"
    expires     = "2027-03-31"
    managed_by  = "terraform"
  }
}

run "servicio_interno_con_cmek" {
  command = plan

  assert {
    condition     = google_cloud_run_v2_service.agente.ingress == "INGRESS_TRAFFIC_INTERNAL_ONLY"
    error_message = "El agente solo acepta tráfico interno."
  }

  assert {
    condition     = google_cloud_run_v2_service.agente.invoker_iam_disabled == false
    error_message = "Invocar al agente debe requerir IAM."
  }

  assert {
    condition     = google_cloud_run_v2_service.agente.template[0].encryption_key == var.llave_run
    error_message = "La imagen del agente debe cifrarse con CMEK."
  }

  assert {
    condition     = google_cloud_run_v2_service.agente.template[0].scaling[0].min_instance_count == 0
    error_message = "El agente debe escalar a cero."
  }

  assert {
    condition     = google_cloud_run_v2_service.agente.labels["expires"] == "2027-03-31"
    error_message = "El servicio debe llevar las etiquetas."
  }
}

run "toda_la_salida_por_la_vpc" {
  command = plan

  assert {
    condition     = google_cloud_run_v2_service.agente.template[0].vpc_access[0].egress == "ALL_TRAFFIC"
    error_message = "Toda la salida del agente debe pasar por la VPC."
  }

  assert {
    condition     = google_cloud_run_v2_service.agente.template[0].vpc_access[0].network_interfaces[0].subnetwork == var.subred
    error_message = "El agente debe usar salida directa a la subred del sandbox."
  }
}

run "agente_solo_invoca_servicios_aprobados" {
  command = apply

  assert {
    condition     = toset([for m in google_cloud_run_v2_service_iam_member.herramientas : "${m.project}/${m.name}"]) == toset(["redesaura-ai-platform/api-inventario", "redesaura-ai-data/api-ventas"])
    error_message = "El agente recibe invoker exactamente en los servicios aprobados."
  }

  assert {
    condition     = alltrue([for m in google_cloud_run_v2_service_iam_member.herramientas : m.role == "roles/run.invoker" && m.member == "serviceAccount:${google_service_account.agente.email}"])
    error_message = "En los servicios aprobados el agente solo recibe roles/run.invoker."
  }

  assert {
    condition     = toset([for m in google_project_iam_member.agente : m.role]) == toset(["roles/aiplatform.user", "roles/logging.logWriter"])
    error_message = "En su proyecto el agente solo recibe aiplatform.user y logging.logWriter."
  }

  assert {
    condition     = google_cloud_run_v2_service.agente.template[0].service_account == google_service_account.agente.email
    error_message = "El agente corre con su propia cuenta de servicio."
  }
}

run "sin_invocador_publico" {
  command = plan

  assert {
    condition     = alltrue([for m in google_cloud_run_v2_service_iam_member.invocadores : !contains(["allUsers", "allAuthenticatedUsers"], m.member) && m.role == "roles/run.invoker"])
    error_message = "Solo los invocadores listados pueden llamar al agente."
  }
}

run "sin_servicios_aprobados_no_hay_herramientas" {
  command = plan

  variables {
    servicios_aprobados = []
  }

  assert {
    condition     = length(google_cloud_run_v2_service_iam_member.herramientas) == 0
    error_message = "Sin servicios aprobados el agente no recibe permisos sobre otros servicios."
  }
}

run "invocador_publico_falla" {
  command = plan

  variables {
    invocadores = ["allUsers"]
  }

  expect_failures = [var.invocadores]
}

run "servicio_aprobado_mal_formado_falla" {
  command = plan

  variables {
    servicios_aprobados = ["https://api-inventario-abc.a.run.app"]
  }

  expect_failures = [var.servicios_aprobados]
}

run "imagen_fuera_de_artifact_registry_falla" {
  command = plan

  variables {
    imagen = "docker.io/library/python:3.12"
  }

  expect_failures = [var.imagen]
}
