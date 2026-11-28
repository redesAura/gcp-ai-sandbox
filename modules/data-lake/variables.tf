variable "proyecto" {
  description = "Proyecto del lago de datos (<prefijo>-ai-data)"
  type        = string
}

variable "nombre" {
  description = "Prefijo de los recursos, por ejemplo redesaura-aisbx-datos"
  type        = string

  validation {
    # Se le agrega -curated, y el nombre de un bucket no pasa de 63 caracteres
    condition     = can(regex("^[a-z][a-z0-9-]{1,53}[a-z0-9]$", var.nombre))
    error_message = "nombre debe tener de 3 a 55 caracteres en minúsculas, números o guiones, empezar con letra y no terminar en guion."
  }
}

variable "region" {
  description = "Región de los buckets y datasets"
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east4"], var.region)
    error_message = "La región debe ser us-central1 o us-east4."
  }
}

variable "llave_storage" {
  description = "ID de la llave KMS para los buckets"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_storage))
    error_message = "llave_storage debe ser el ID completo de una llave KMS."
  }
}

variable "llave_bigquery" {
  description = "ID de la llave KMS para los datasets"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_bigquery))
    error_message = "llave_bigquery debe ser el ID completo de una llave KMS."
  }
}

variable "etiquetas" {
  description = "Etiquetas de los buckets y datasets"
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.etiquetas), k)])
    error_message = "Las etiquetas deben incluir team, owner, cost_center, expires y managed_by."
  }
}

variable "lectores_curated" {
  description = "Miembros IAM que pueden leer la zona curated"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for m in var.lectores_curated : can(regex("^(user|group|serviceAccount|domain|principal|principalSet):", m))])
    error_message = "Cada lector debe ser un miembro IAM con prefijo (group:, serviceAccount:, ...); allUsers y allAuthenticatedUsers no se permiten."
  }
}

variable "escritores_raw" {
  description = "Miembros IAM que suben archivos al bucket raw, sin poder leerlos"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for m in var.escritores_raw : can(regex("^(user|group|serviceAccount|domain|principal|principalSet):", m))])
    error_message = "Cada escritor debe ser un miembro IAM con prefijo (group:, serviceAccount:, ...); allUsers y allAuthenticatedUsers no se permiten."
  }
}

variable "cuentas_dlp" {
  description = "Miembros IAM que leen raw y escriben curated (el agente de Sensitive Data Protection)"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for m in var.cuentas_dlp : can(regex("^serviceAccount:", m))])
    error_message = "cuentas_dlp solo acepta cuentas de servicio (serviceAccount:...)."
  }
}

variable "sensibilidad" {
  description = "Valor del tag sensibilidad por zona (raw, curated), como tagValues/123"
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for zona, valor in var.sensibilidad : contains(["raw", "curated"], zona) && can(regex("^tagValues/[0-9]+$", valor))])
    error_message = "sensibilidad solo acepta las zonas raw y curated, con valores tagValues/<id>."
  }
}

variable "dias_version_no_actual" {
  description = "Días que se guardan las versiones anteriores de un objeto antes de borrarlas"
  type        = number
  default     = 30

  validation {
    condition     = var.dias_version_no_actual >= 1
    error_message = "dias_version_no_actual debe ser al menos 1."
  }
}
