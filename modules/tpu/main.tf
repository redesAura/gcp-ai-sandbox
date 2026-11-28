resource "google_tpu_v2_vm" "tpu" {
  provider = google-beta

  name             = var.nombre
  project          = var.proyecto
  zone             = var.zona
  accelerator_type = var.tipo_acelerador
  runtime_version  = var.version_runtime
  labels           = var.etiquetas

  metadata = {
    enable-oslogin = "TRUE"
  }

  network_config {
    network             = var.red
    subnetwork          = var.subred
    enable_external_ips = false
    can_ip_forward      = false
  }

  scheduling_config {
    spot = var.spot
  }

  service_account {
    email = var.cuenta_servicio
    scope = ["https://www.googleapis.com/auth/cloud-platform"]
  }
}
