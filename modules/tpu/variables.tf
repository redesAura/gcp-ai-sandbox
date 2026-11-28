variable "proyecto" {
  description = "Proyecto donde se crea la TPU"
  type        = string
}

variable "nombre" {
  description = "Nombre de la VM de TPU"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,61}[a-z0-9]$", var.nombre))
    error_message = "El nombre debe ser [a-z0-9-], empezar con letra y no terminar en guion."
  }
}

variable "zona" {
  description = "Zona con cuota de TPU aprobada, por ejemplo us-central1-a"
  type        = string

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+-[a-z]$", var.zona))
    error_message = "zona debe tener la forma region-zona, por ejemplo us-central1-a."
  }
}

variable "tipo_acelerador" {
  description = "Tipo y tamaño de TPU, por ejemplo v5litepod-8"
  type        = string

  validation {
    condition     = can(regex("^v[0-9]+[a-z]*(pod)?-[0-9]+$", var.tipo_acelerador))
    error_message = "tipo_acelerador debe tener la forma <versión>-<núcleos>, por ejemplo v5litepod-8."
  }
}

variable "version_runtime" {
  description = "Versión de software de la TPU; depende del tipo (v2-alpha-tpuv5-lite para v5e)"
  type        = string
}

variable "red" {
  description = "self_link o ID de la VPC compartida"
  type        = string
}

variable "subred" {
  description = "self_link o ID de la subred compartida"
  type        = string
}

variable "spot" {
  description = "Usa capacidad Spot"
  type        = bool
  default     = true
}

variable "cuenta_servicio" {
  description = "Correo de la cuenta de servicio que usa la TPU"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+@[a-z0-9-]+\\.iam\\.gserviceaccount\\.com$", var.cuenta_servicio))
    error_message = "cuenta_servicio debe ser el correo de una cuenta de servicio de usuario."
  }
}

variable "etiquetas" {
  description = "Etiquetas de la TPU"
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.etiquetas), k)])
    error_message = "Las etiquetas deben incluir team, owner, cost_center, expires y managed_by."
  }
}
