variable "proyecto" {
  description = "Proyecto del sandbox"
  type        = string
}

variable "region" {
  description = "Región del endpoint"
  type        = string
  default     = "us-central1"

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+$", var.region))
    error_message = "region debe ser una región, por ejemplo us-central1."
  }
}

variable "nombre" {
  description = "Nombre visible del endpoint y prefijo de los recursos de red, por ejemplo redesaura-aisbx-analitica-endpoint"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,56}[a-z0-9]$", var.nombre))
    error_message = "nombre debe ser [a-z0-9-], empezar con letra, no terminar en guion y tener como máximo 58 caracteres."
  }
}

variable "id_endpoint" {
  description = "ID numérico del endpoint; si es null se calcula a partir de proyecto, región y nombre"
  type        = string
  default     = null

  validation {
    condition     = var.id_endpoint == null || can(regex("^[1-9][0-9]{0,9}$", var.id_endpoint))
    error_message = "id_endpoint debe ser numérico, sin ceros a la izquierda y de hasta 10 dígitos."
  }
}

variable "proyectos_permitidos" {
  description = "Proyectos extra que pueden conectarse al endpoint por PSC; el del sandbox siempre está incluido"
  type        = list(string)
  default     = []
}

variable "llave_aiplatform" {
  description = "ID de la llave CMEK de aiplatform"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_aiplatform))
    error_message = "llave_aiplatform debe ser el ID completo de una llave de Cloud KMS."
  }
}

variable "tabla_registro" {
  description = "Tabla de BigQuery para el registro de peticiones y respuestas, en formato bq://proyecto.dataset.tabla; el dataset debe existir y la tabla no"
  type        = string

  validation {
    condition     = can(regex("^bq://[a-z][a-z0-9-]{4,28}[a-z0-9]\\.[A-Za-z0-9_]+\\.[A-Za-z0-9_-]+$", var.tabla_registro))
    error_message = "tabla_registro debe tener la forma bq://proyecto.dataset.tabla."
  }
}

variable "tasa_muestreo" {
  description = "Fracción de peticiones que se registran, mayor que 0 y hasta 1"
  type        = number
  default     = 1.0

  validation {
    condition     = var.tasa_muestreo > 0 && var.tasa_muestreo <= 1
    error_message = "tasa_muestreo debe ser mayor que 0 y como máximo 1."
  }
}

variable "adjunto_servicio" {
  description = "Service attachment del endpoint; existe solo después de desplegar un modelo. Si se pasa, se crea el endpoint de PSC en la subred"
  type        = string
  default     = null

  validation {
    condition     = var.adjunto_servicio == null || can(regex("^projects/[^/]+/regions/[^/]+/serviceAttachments/[^/]+$", var.adjunto_servicio))
    error_message = "adjunto_servicio debe tener la forma projects/<p>/regions/<r>/serviceAttachments/<nombre>."
  }
}

variable "red" {
  description = "self_link o ID de la VPC compartida donde vive el endpoint de PSC"
  type        = string
  default     = null
}

variable "subred" {
  description = "self_link o ID de la subred compartida del equipo para la IP de PSC"
  type        = string
  default     = null
}

variable "etiquetas" {
  description = "Etiquetas de los recursos"
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.etiquetas), k)])
    error_message = "Las etiquetas deben incluir team, owner, cost_center, expires y managed_by."
  }
}
