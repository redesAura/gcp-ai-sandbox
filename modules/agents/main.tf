locals {
  miembro_agente = "serviceAccount:${google_service_account.agente.email}"

  servicios_aprobados = {
    for s in var.servicios_aprobados : s => regex("^projects/(?P<proyecto>[^/]+)/locations/(?P<region>[^/]+)/services/(?P<nombre>[^/]+)$", s)
  }
}

resource "google_service_account" "agente" {
  project      = var.proyecto
  account_id   = "${trimsuffix(substr(var.nombre, 0, 26), "-")}-sa"
  display_name = "Agente ${var.nombre}"
}

resource "google_project_iam_member" "agente" {
  for_each = toset(["roles/aiplatform.user", "roles/logging.logWriter"])

  project = var.proyecto
  role    = each.value
  member  = local.miembro_agente
}

resource "google_cloud_run_v2_service" "agente" {
  name                 = var.nombre
  project              = var.proyecto
  location             = var.region
  ingress              = "INGRESS_TRAFFIC_INTERNAL_ONLY"
  invoker_iam_disabled = false
  deletion_protection  = false
  labels               = var.etiquetas

  template {
    service_account       = google_service_account.agente.email
    encryption_key        = var.llave_run
    execution_environment = "EXECUTION_ENVIRONMENT_GEN2"
    labels                = var.etiquetas

    scaling {
      min_instance_count = 0
      max_instance_count = var.max_instancias
    }

    # Toda la salida va a la VPC para que aplique la lista permitida del firewall jerárquico
    vpc_access {
      egress = "ALL_TRAFFIC"
      network_interfaces {
        subnetwork = var.subred
      }
    }

    containers {
      image = var.imagen

      dynamic "env" {
        for_each = var.variables_entorno
        content {
          name  = env.key
          value = env.value
        }
      }
    }
  }

  # Cloud Run devuelve un bloque scaling del servicio (instancias en 0) que no se declara: el escalado
  # que importa es el de la plantilla (de 0 a max_instancias)
  lifecycle {
    ignore_changes = [scaling]
  }
}

resource "google_cloud_run_v2_service_iam_member" "invocadores" {
  for_each = toset(var.invocadores)

  project  = var.proyecto
  location = var.region
  name     = google_cloud_run_v2_service.agente.name
  role     = "roles/run.invoker"
  member   = each.value
}

resource "google_cloud_run_v2_service_iam_member" "herramientas" {
  for_each = local.servicios_aprobados

  project  = each.value.proyecto
  location = each.value.region
  name     = each.value.nombre
  role     = "roles/run.invoker"
  member   = local.miembro_agente
}
