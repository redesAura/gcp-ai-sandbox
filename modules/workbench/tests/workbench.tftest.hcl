mock_provider "google" {}

mock_provider "google-beta" {}

variables {
  proyecto        = "aisbx-analitica"
  nombre          = "wb-analitica"
  zona            = "us-central1-a"
  red             = "projects/redesaura-net-hub/global/networks/vpc-spoke"
  subred          = "projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-aisbx-analitica"
  llave_compute   = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/compute"
  cuenta_servicio = "sa-analitica@aisbx-analitica.iam.gserviceaccount.com"

  etiquetas = {
    team        = "analitica"
    owner       = "gcp-ai-analitica"
    cost_center = "cc-ia"
    expires     = "2027-03-31"
    managed_by  = "terraform"
  }
}

run "sin_ip_publica" {
  command = plan

  assert {
    condition     = google_workbench_instance.instancia.gce_setup[0].disable_public_ip
    error_message = "La instancia no puede tener IP pública."
  }

  assert {
    condition     = length(google_workbench_instance.instancia.gce_setup[0].network_interfaces[0].access_configs) == 0
    error_message = "La interfaz de red no debe tener access_configs."
  }

  assert {
    condition     = google_workbench_instance.instancia.disable_proxy_access == false
    error_message = "El acceso por proxy a JupyterLab debe quedar activo."
  }
}

run "apagado_por_inactividad_de_60_minutos" {
  command = plan

  assert {
    condition     = google_workbench_instance.instancia.gce_setup[0].metadata["idle-timeout-seconds"] == "3600"
    error_message = "Por defecto la instancia se apaga tras 3600 segundos sin uso."
  }
}

run "cmek_en_discos" {
  command = plan

  assert {
    condition     = google_workbench_instance.instancia.gce_setup[0].boot_disk[0].disk_encryption == "CMEK" && google_workbench_instance.instancia.gce_setup[0].boot_disk[0].kms_key == var.llave_compute
    error_message = "El disco de arranque debe usar CMEK."
  }

  assert {
    condition     = google_workbench_instance.instancia.gce_setup[0].data_disks[0].disk_encryption == "CMEK" && google_workbench_instance.instancia.gce_setup[0].data_disks[0].kms_key == var.llave_compute
    error_message = "El disco de datos debe usar CMEK."
  }
}

run "imagen_y_vm_blindada" {
  command = plan

  assert {
    condition     = google_workbench_instance.instancia.gce_setup[0].vm_image[0].family == "workbench-instances"
    error_message = "Debe usar la imagen de Workbench con frameworks de ML."
  }

  assert {
    condition     = google_workbench_instance.instancia.gce_setup[0].shielded_instance_config[0].enable_secure_boot
    error_message = "La instancia debe ser una VM blindada."
  }

  assert {
    condition     = length(google_workbench_instance.instancia.gce_setup[0].accelerator_configs) == 0
    error_message = "Sin acelerador no se agrega GPU."
  }

  assert {
    condition     = google_workbench_instance.instancia.labels["expires"] == "2027-03-31"
    error_message = "La instancia debe llevar las etiquetas."
  }
}

run "con_gpu_l4" {
  command = plan

  variables {
    tipo_maquina = "g2-standard-8"
    acelerador   = { tipo = "NVIDIA_L4" }
  }

  assert {
    condition     = google_workbench_instance.instancia.gce_setup[0].accelerator_configs[0].type == "NVIDIA_L4" && google_workbench_instance.instancia.gce_setup[0].accelerator_configs[0].core_count == "1"
    error_message = "Debe agregarse una GPU NVIDIA_L4."
  }

  assert {
    condition     = google_workbench_instance.instancia.gce_setup[0].metadata["install-nvidia-driver"] == "True"
    error_message = "Con GPU deben instalarse los drivers."
  }
}

run "minutos_menores_a_10_fallan" {
  command = plan

  variables {
    minutos_inactividad = 5
  }

  expect_failures = [var.minutos_inactividad]
}

run "acelerador_desconocido_falla" {
  command = plan

  variables {
    acelerador = { tipo = "nvidia-l4" }
  }

  expect_failures = [var.acelerador]
}

run "acelerador_con_maquina_de_otra_familia_falla" {
  command = plan

  variables {
    tipo_maquina = "e2-standard-4"
    acelerador   = { tipo = "NVIDIA_L4" }
  }

  expect_failures = [var.acelerador]
}

run "t4_en_maquina_g2_falla" {
  command = plan

  variables {
    tipo_maquina = "g2-standard-8"
    acelerador   = { tipo = "NVIDIA_TESLA_T4" }
  }

  expect_failures = [var.acelerador]
}

run "a100_en_maquina_a2" {
  command = plan

  variables {
    tipo_maquina = "a2-highgpu-1g"
    acelerador   = { tipo = "NVIDIA_TESLA_A100" }
  }

  assert {
    condition     = google_workbench_instance.instancia.gce_setup[0].accelerator_configs[0].type == "NVIDIA_TESLA_A100"
    error_message = "Un A100 en una máquina a2 debe aceptarse."
  }
}

run "mas_de_un_dueno_falla" {
  command = plan

  variables {
    duenos = ["a@empresa.com", "b@empresa.com"]
  }

  expect_failures = [var.duenos]
}
