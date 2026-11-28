variable "proyecto" {
  description = "Proyecto del sandbox"
  type        = string
}

variable "region" {
  description = "Región de los recursos de Vertex AI"
  type        = string
  default     = "us-central1"

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+$", var.region))
    error_message = "region debe ser una región, por ejemplo us-central1."
  }
}

variable "nombre" {
  description = "Prefijo de los recursos, por ejemplo redesaura-aisbx-analitica"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,53}[a-z0-9]$", var.nombre))
    error_message = "nombre debe ser [a-z0-9-], empezar con letra, no terminar en guion y tener como máximo 55 caracteres."
  }
}

variable "cuenta_servicio_id" {
  description = "ID de la cuenta de servicio de entrenamiento"
  type        = string
  default     = "sa-vertex-training"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.cuenta_servicio_id))
    error_message = "cuenta_servicio_id debe tener de 6 a 30 caracteres [a-z0-9-] y empezar con letra."
  }
}

variable "repositorio" {
  description = "ID del repositorio de Artifact Registry con las imágenes de entrenamiento (projects/<p>/locations/<r>/repositories/<nombre>)"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/repositories/[^/]+$", var.repositorio))
    error_message = "repositorio debe tener la forma projects/<p>/locations/<r>/repositories/<nombre>."
  }
}

variable "llave_aiplatform" {
  description = "ID de la llave CMEK de aiplatform para TensorBoard y el metadata store"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_aiplatform))
    error_message = "llave_aiplatform debe ser el ID completo de una llave de Cloud KMS."
  }
}

variable "llave_storage" {
  description = "ID de la llave CMEK de storage para el bucket de staging"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_storage))
    error_message = "llave_storage debe ser el ID completo de una llave de Cloud KMS."
  }
}

variable "dias_staging" {
  description = "Días que viven los objetos del bucket de staging antes de borrarse"
  type        = number
  default     = 30

  validation {
    condition     = var.dias_staging >= 1 && floor(var.dias_staging) == var.dias_staging
    error_message = "dias_staging debe ser un entero de al menos 1."
  }
}

variable "etiquetas" {
  description = "Etiquetas de los recursos"
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.etiquetas), k)])
    error_message = "Las etiquetas deben incluir team, owner, cost_center, expires y managed_by."
  }
}
