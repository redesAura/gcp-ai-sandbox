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

  # GPUS-ALL-REGIONS suele ser 0 en proyectos nuevos y bloquea cualquier GPU aunque haya cuota regional
  total_gpu_demanda = sum(concat([0], values(var.cuotas_gpu)))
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

resource "google_cloud_quotas_quota_preference" "gpu_global" {
  count = length(var.cuotas_gpu) > 0 ? 1 : 0

  parent               = "projects/${google_project.proyecto.project_id}"
  name                 = "compute_googleapis_com-gpus-all-regions"
  service              = "compute.googleapis.com"
  quota_id             = "GPUS-ALL-REGIONS-per-project"
  contact_email        = var.contacto_cuotas
  justification        = "Total de GPU bajo demanda del sandbox definido en su archivo de equipo"
  ignore_safety_checks = "QUOTA_DECREASE_PERCENTAGE_TOO_HIGH"

  # Cuota global: sin dimensiones
  dimensions = {}

  quota_config {
    preferred_value = tostring(local.total_gpu_demanda)
  }

  depends_on = [google_project_service.api]
}
