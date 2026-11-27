variable "proyecto" {
  description = "Proyecto del sandbox"
  type        = string
}

variable "region" {
  description = "Región del índice"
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
    condition     = can(regex("^[a-z][a-z0-9-]{0,48}[a-z0-9]$", var.nombre))
    error_message = "nombre debe ser [a-z0-9-], empezar con letra, no terminar en guion y tener como máximo 50 caracteres."
  }
}

variable "dimensiones" {
  description = "Dimensiones de los vectores; 768 es la salida de text-embedding-005"
  type        = number
  default     = 768

  validation {
    condition     = var.dimensiones >= 1 && floor(var.dimensiones) == var.dimensiones
    error_message = "dimensiones debe ser un entero positivo."
  }
}

variable "distancia" {
  description = "Medida de distancia; DOT_PRODUCT_DISTANCE con vectores normalizados equivale a coseno"
  type        = string
  default     = "DOT_PRODUCT_DISTANCE"

  validation {
    condition     = contains(["DOT_PRODUCT_DISTANCE", "COSINE_DISTANCE", "SQUARED_L2_DISTANCE", "L1_DISTANCE"], var.distancia)
    error_message = "distancia debe ser DOT_PRODUCT_DISTANCE, COSINE_DISTANCE, SQUARED_L2_DISTANCE o L1_DISTANCE."
  }
}

variable "tipo_maquina" {
  description = "Tipo de máquina de las réplicas; con shards SMALL alcanza e2-standard-2"
  type        = string
  default     = "e2-standard-2"

  validation {
    condition     = contains(["e2-standard-2", "e2-standard-16", "e2-highmem-16", "n1-standard-16", "n1-standard-32", "n2d-standard-32"], var.tipo_maquina)
    error_message = "tipo_maquina debe ser uno de los tipos que admite Vector Search, por ejemplo e2-standard-2."
  }
}

variable "replicas_max" {
  description = "Réplicas máximas del índice desplegado; la mínima es 1"
  type        = number
  default     = 2

  validation {
    condition     = var.replicas_max >= 1 && floor(var.replicas_max) == var.replicas_max
    error_message = "replicas_max debe ser un entero de al menos 1."
  }
}

variable "proyectos_permitidos" {
  description = "Proyectos extra que pueden conectarse al endpoint por PSC; el del sandbox siempre está incluido"
  type        = list(string)
  default     = []
}

variable "red" {
  description = "self_link o ID de la VPC compartida donde vive el endpoint de PSC"
  type        = string
}

variable "subred" {
  description = "self_link o ID de la subred compartida del equipo para la IP de PSC"
  type        = string
}

variable "etiquetas" {
  description = "Etiquetas de los recursos"
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.etiquetas), k)])
    error_message = "Las etiquetas deben incluir team, owner, cost_center, expires y managed_by."
  }
}
