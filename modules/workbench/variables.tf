variable "proyecto" {
  description = "Proyecto del sandbox donde vive la instancia"
  type        = string
}

variable "nombre" {
  description = "Nombre de la instancia de Workbench"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,61}[a-z0-9]$", var.nombre))
    error_message = "El nombre debe ser [a-z0-9-], empezar con letra y no terminar en guion."
  }
}

variable "zona" {
  description = "Zona de la instancia, por ejemplo us-central1-a"
  type        = string

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+-[a-z]$", var.zona))
    error_message = "zona debe tener la forma region-zona, por ejemplo us-central1-a."
  }
}

variable "tipo_maquina" {
  description = "Tipo de máquina; con GPU debe ser de la familia del acelerador (n1-* para T4, g2-* para L4, a2-* para A100, a3-* para H100)"
  type        = string
  default     = "e2-standard-4"
}

variable "disco_datos_gb" {
  description = "Tamaño del disco de datos en GB; el de arranque queda en 150, el mínimo de Workbench"
  type        = number
  default     = 100

  validation {
    condition     = var.disco_datos_gb >= 10 && floor(var.disco_datos_gb) == var.disco_datos_gb
    error_message = "disco_datos_gb debe ser un entero de al menos 10."
  }
}

variable "acelerador" {
  description = "GPU opcional, por ejemplo { tipo = \"NVIDIA_L4\", cantidad = 1 }"
  type = object({
    tipo     = string
    cantidad = optional(number, 1)
  })
  default = null

  validation {
    condition     = var.acelerador == null || contains(["NVIDIA_TESLA_T4", "NVIDIA_L4", "NVIDIA_TESLA_A100", "NVIDIA_A100_80GB", "NVIDIA_H100_80GB"], try(var.acelerador.tipo, ""))
    error_message = "acelerador.tipo debe ser NVIDIA_TESLA_T4, NVIDIA_L4, NVIDIA_TESLA_A100, NVIDIA_A100_80GB o NVIDIA_H100_80GB."
  }

  validation {
    condition     = var.acelerador == null || try(var.acelerador.cantidad >= 1, false)
    error_message = "acelerador.cantidad debe ser al menos 1."
  }

  validation {
    condition = var.acelerador == null || startswith(var.tipo_maquina, lookup({
      NVIDIA_TESLA_T4   = "n1-"
      NVIDIA_L4         = "g2-"
      NVIDIA_TESLA_A100 = "a2-"
      NVIDIA_A100_80GB  = "a2-"
      NVIDIA_H100_80GB  = "a3-"
    }, try(var.acelerador.tipo, ""), "-"))
    error_message = "tipo_maquina no corresponde al acelerador: NVIDIA_TESLA_T4 usa n1-*, NVIDIA_L4 g2-*, NVIDIA_TESLA_A100 y NVIDIA_A100_80GB a2-*, NVIDIA_H100_80GB a3-*."
  }
}

variable "red" {
  description = "self_link o ID de la VPC compartida"
  type        = string
}

variable "subred" {
  description = "self_link o ID de la subred compartida"
  type        = string
}

variable "llave_compute" {
  description = "ID de la llave CMEK de compute para los discos de arranque y de datos"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_compute))
    error_message = "llave_compute debe ser el ID completo de una llave de Cloud KMS."
  }
}

variable "cuenta_servicio" {
  description = "Correo de la cuenta de servicio de la instancia"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+@[a-z0-9-]+\\.iam\\.gserviceaccount\\.com$", var.cuenta_servicio))
    error_message = "cuenta_servicio debe ser el correo de una cuenta de servicio de usuario."
  }
}

variable "minutos_inactividad" {
  description = "Minutos sin actividad antes de apagar la instancia"
  type        = number
  default     = 60

  validation {
    condition     = var.minutos_inactividad >= 10 && floor(var.minutos_inactividad) == var.minutos_inactividad
    error_message = "minutos_inactividad debe ser un entero de al menos 10."
  }
}

variable "duenos" {
  description = "Dueño de la instancia (modo de un solo usuario); Workbench admite como máximo uno"
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.duenos) <= 1
    error_message = "Workbench admite como máximo un dueño por instancia."
  }
}

variable "etiquetas" {
  description = "Etiquetas de la instancia"
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.etiquetas), k)])
    error_message = "Las etiquetas deben incluir team, owner, cost_center, expires y managed_by."
  }
}
