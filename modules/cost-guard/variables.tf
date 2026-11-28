variable "proyecto" {
  description = "Proyecto donde viven el tópico y la función, normalmente <prefijo>-ai-platform"
  type        = string
}

variable "region" {
  description = "Región de la función, del bucket de código y del repositorio de imágenes"
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east4"], var.region)
    error_message = "La región debe ser us-central1 o us-east4."
  }
}

variable "nombre" {
  description = "Prefijo de los recursos, por ejemplo redesaura-cost-guard"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,38}[a-z0-9]$", var.nombre))
    error_message = "nombre debe tener de 4 a 40 caracteres en minúsculas, números o guiones, empezar con letra y no terminar en guion."
  }
}

variable "llave_pubsub" {
  description = "ID de la llave CMEK de pubsub para el tópico de avisos"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_pubsub))
    error_message = "llave_pubsub debe ser el ID completo de una llave de Cloud KMS."
  }
}

variable "llave_storage" {
  description = "ID de la llave CMEK de storage para el bucket con el código de la función"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_storage))
    error_message = "llave_storage debe ser el ID completo de una llave de Cloud KMS."
  }
}

variable "llave_artifactregistry" {
  description = "ID de la llave CMEK de artifactregistry; cifra el repositorio de la imagen y la función"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_artifactregistry))
    error_message = "llave_artifactregistry debe ser el ID completo de una llave de Cloud KMS."
  }
}

variable "regiones_vertex" {
  description = "Regiones donde la función busca endpoints y trabajos de Vertex AI y TPU VM (en sus zonas)"
  type        = list(string)
  default     = ["us-central1", "us-east4"]

  validation {
    condition     = length(var.regiones_vertex) > 0 && alltrue([for r in var.regiones_vertex : contains(["us-central1", "us-east4"], r)])
    error_message = "regiones_vertex solo admite us-central1 y us-east4."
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

variable "prefijo_sandbox" {
  description = "Prefijo de los IDs de proyecto de los sandboxes (<prefijo>-aisbx-); la función ignora cualquier otro proyecto"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*-aisbx-$", var.prefijo_sandbox))
    error_message = "prefijo_sandbox debe terminar en -aisbx-, por ejemplo redesaura-aisbx-."
  }
}
