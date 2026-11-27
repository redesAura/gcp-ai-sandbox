variable "proyecto" {
  description = "Proyecto del sandbox donde corre el agente"
  type        = string
}

variable "region" {
  description = "Región del servicio de Cloud Run"
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east4"], var.region)
    error_message = "La región debe ser us-central1 o us-east4."
  }
}

variable "nombre" {
  description = "Nombre del servicio del agente, por ejemplo redesaura-aisbx-analitica-agente"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,47}[a-z0-9]$", var.nombre))
    error_message = "nombre debe tener de 3 a 49 caracteres en minúsculas, números o guiones, empezar con letra y no terminar en guion."
  }
}

variable "imagen" {
  description = "Imagen del agente en Artifact Registry, por ejemplo us-central1-docker.pkg.dev/<proyecto>/<repo>/agente:v1"
  type        = string

  validation {
    # Cloud Run con CMEK solo acepta imágenes de Artifact Registry
    condition     = can(regex("^[a-z0-9-]+-docker\\.pkg\\.dev/[^/]+/[^/]+/.+", var.imagen))
    error_message = "imagen debe estar en Artifact Registry (<región>-docker.pkg.dev/<proyecto>/<repo>/<imagen>)."
  }
}

variable "subred" {
  description = "ID o self_link de la subred compartida del sandbox, para la salida directa a la VPC"
  type        = string

  validation {
    condition     = can(regex("projects/[^/]+/regions/[^/]+/subnetworks/[^/]+$", var.subred))
    error_message = "subred debe ser el ID o self_link de una subred."
  }
}

variable "llave_run" {
  description = "ID de la llave KMS con la que Cloud Run cifra la imagen del agente"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_run))
    error_message = "llave_run debe ser el ID completo de una llave KMS."
  }
}

variable "invocadores" {
  description = "Miembros IAM que pueden invocar al agente"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for m in var.invocadores : can(regex("^(user|group|serviceAccount|principal|principalSet):", m))])
    error_message = "Cada invocador debe ser un miembro IAM con prefijo (group:, serviceAccount:, ...); allUsers y allAuthenticatedUsers no se permiten."
  }
}

variable "servicios_aprobados" {
  description = "APIs internas que el agente puede usar como herramientas: IDs de servicios de Cloud Run (projects/<p>/locations/<región>/services/<nombre>)"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for s in var.servicios_aprobados : can(regex("^projects/[^/]+/locations/[^/]+/services/[^/]+$", s))])
    error_message = "Cada servicio aprobado debe tener la forma projects/<p>/locations/<región>/services/<nombre>."
  }
}

variable "variables_entorno" {
  description = "Variables de entorno del agente, por ejemplo el modelo o la plantilla de Model Armor"
  type        = map(string)
  default     = {}
}

variable "max_instancias" {
  description = "Máximo de instancias del servicio; el mínimo es cero"
  type        = number
  default     = 3

  validation {
    condition     = var.max_instancias >= 1 && var.max_instancias <= 20 && floor(var.max_instancias) == var.max_instancias
    error_message = "max_instancias debe ser un entero entre 1 y 20."
  }
}

variable "etiquetas" {
  description = "Etiquetas del servicio"
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.etiquetas), k)])
    error_message = "Las etiquetas deben incluir team, owner, cost_center, expires y managed_by."
  }
}
