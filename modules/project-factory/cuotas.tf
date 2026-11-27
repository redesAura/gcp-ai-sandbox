locals {
  familias_gpu = {
    nvidia-l4        = "NVIDIA_L4"
    nvidia-t4        = "NVIDIA_T4"
    nvidia-a100      = "NVIDIA_A100"
    nvidia-a100-80gb = "NVIDIA_A100_80GB"
    nvidia-h100      = "NVIDIA_H100"
    nvidia-h100-mega = "NVIDIA_H100_MEGA"
  }

  # Spot consume la cuota PREEMPTIBLE; sin limitarla, las GPU Spot quedarían fuera del tope
  tipos_cuota_gpu = {
    demanda = "GPUS-PER-GPU-FAMILY-per-project-region"
    spot    = "PREEMPTIBLE-GPUS-PER-GPU-FAMILY-per-project-region"
  }

  cuotas_gpu = merge([
    for familia, cantidad in var.cuotas_gpu : {
      for tipo, quota_id in local.tipos_cuota_gpu : "${familia}/${tipo}" => {
        familia  = familia
        tipo     = tipo
        quota_id = quota_id
        cantidad = cantidad
      }
    }
  ]...)
}

resource "google_cloud_quotas_quota_preference" "gpu" {
  for_each = local.cuotas_gpu

  parent        = "projects/${google_project.proyecto.project_id}"
  name          = "compute_googleapis_com-${each.value.tipo}-${each.value.familia}-${var.region}"
  service       = "compute.googleapis.com"
  quota_id      = each.value.quota_id
  contact_email = var.contacto_cuotas
  justification = "Tope de GPU del sandbox definido en su archivo de equipo"
  # Bajar la cuota por defecto más de 10 % requiere saltar esta verificación
  ignore_safety_checks = "QUOTA_DECREASE_PERCENTAGE_TOO_HIGH"

  dimensions = {
    region     = var.region
    gpu_family = local.familias_gpu[each.value.familia]
  }

  quota_config {
    preferred_value = tostring(each.value.cantidad)
  }

  depends_on = [google_project_service.api]
}
