locals {
  metadatos_gpu = var.acelerador == null ? {} : { install-nvidia-driver = "True" }
}

resource "google_workbench_instance" "instancia" {
  name                 = var.nombre
  project              = var.proyecto
  location             = var.zona
  instance_owners      = length(var.duenos) > 0 ? var.duenos : null
  disable_proxy_access = false
  labels               = var.etiquetas

  gce_setup {
    machine_type      = var.tipo_maquina
    disable_public_ip = true

    # La familia por defecto trae JupyterLab, TensorFlow y PyTorch
    vm_image {
      project = "cloud-notebooks-managed"
      family  = "workbench-instances"
    }

    dynamic "accelerator_configs" {
      for_each = var.acelerador == null ? [] : [var.acelerador]
      content {
        type       = accelerator_configs.value.tipo
        core_count = tostring(accelerator_configs.value.cantidad)
      }
    }

    network_interfaces {
      network = var.red
      subnet  = var.subred
    }

    service_accounts {
      email = var.cuenta_servicio
    }

    boot_disk {
      disk_type       = "PD_BALANCED"
      disk_size_gb    = "150"
      disk_encryption = "CMEK"
      kms_key         = var.llave_compute
    }

    data_disks {
      disk_type       = "PD_BALANCED"
      disk_size_gb    = tostring(var.disco_datos_gb)
      disk_encryption = "CMEK"
      kms_key         = var.llave_compute
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_vtpm                 = true
      enable_integrity_monitoring = true
    }

    # Las tres primeras las pone Workbench al crear la instancia; declararlas evita que cada plan
    # intente quitarlas (y que el apply falle porque la instancia está encendida)
    metadata = merge(local.metadatos_gpu, {
      enable-antigravity      = "true"
      enable-jupyterlab4      = "true"
      new-proxy-agent-enabled = "true"
      idle-timeout-seconds    = tostring(var.minutos_inactividad * 60)
    })
  }

  # cost-guard y el apagado por inactividad detienen la instancia; el siguiente apply no la enciende
  lifecycle {
    ignore_changes = [desired_state]
  }
}
