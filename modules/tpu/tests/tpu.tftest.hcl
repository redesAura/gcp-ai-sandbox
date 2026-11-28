mock_provider "google" {}

mock_provider "google-beta" {}

variables {
  proyecto        = "aisbx-analitica"
  nombre          = "tpu-analitica"
  zona            = "us-central1-a"
  tipo_acelerador = "v5litepod-8"
  version_runtime = "v2-alpha-tpuv5-lite"
  red             = "projects/redesaura-net-hub/global/networks/vpc-spoke"
  subred          = "projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-aisbx-analitica"
  cuenta_servicio = "sa-analitica@aisbx-analitica.iam.gserviceaccount.com"

  etiquetas = {
    team        = "analitica"
    owner       = "gcp-ai-analitica"
    cost_center = "cc-ia"
    expires     = "2027-03-31"
    managed_by  = "terraform"
  }
}

run "sin_ip_externa" {
  command = plan

  assert {
    condition     = google_tpu_v2_vm.tpu.network_config[0].enable_external_ips == false
    error_message = "La TPU no puede tener IP externa."
  }

  assert {
    condition     = google_tpu_v2_vm.tpu.network_config[0].subnetwork == var.subred
    error_message = "La TPU debe usar la subred compartida."
  }
}

run "spot_por_defecto" {
  command = plan

  assert {
    condition     = google_tpu_v2_vm.tpu.scheduling_config[0].spot
    error_message = "La TPU debe ser Spot por defecto."
  }

  assert {
    condition     = google_tpu_v2_vm.tpu.labels["team"] == "analitica"
    error_message = "La TPU debe llevar las etiquetas."
  }
}

run "spot_desactivable" {
  command = plan

  variables {
    spot = false
  }

  assert {
    condition     = !google_tpu_v2_vm.tpu.scheduling_config[0].spot
    error_message = "spot = false debe respetarse."
  }
}

run "tipo_invalido_falla" {
  command = plan

  variables {
    tipo_acelerador = "tpu-grande"
  }

  expect_failures = [var.tipo_acelerador]
}

run "etiquetas_incompletas_fallan" {
  command = plan

  variables {
    etiquetas = { team = "analitica" }
  }

  expect_failures = [var.etiquetas]
}
