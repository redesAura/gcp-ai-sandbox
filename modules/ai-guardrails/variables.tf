variable "proyecto" {
  description = "Proyecto de la plataforma compartida (<prefijo>-ai-platform)"
  type        = string
}

variable "region" {
  description = "Región de la plantilla de Model Armor y del dataset de registro"
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east4"], var.region)
    error_message = "La región debe ser us-central1 o us-east4."
  }
}

variable "nombre" {
  description = "Prefijo de los recursos, por ejemplo redesaura-guardrails"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,61}[a-z0-9]$", var.nombre))
    error_message = "nombre debe tener de 3 a 63 caracteres en minúsculas, números o guiones, empezar con letra y no terminar en guion."
  }
}

variable "carpeta" {
  description = "Carpeta ai-sandbox (folders/<id>) donde se aplica el piso de Model Armor"
  type        = string

  validation {
    condition     = can(regex("^folders/[0-9]+$", var.carpeta))
    error_message = "carpeta debe tener la forma folders/<id>."
  }
}

variable "proyectos_vertex" {
  description = "IDs de proyecto cuyo piso de Model Armor se conecta a Vertex AI (Google no lo permite a nivel carpeta)"
  type        = list(string)
  default     = []
}

variable "nivel_confianza" {
  description = "Confianza mínima con la que Model Armor marca inyección de prompts y contenido dañino"
  type        = string
  default     = "MEDIUM_AND_ABOVE"

  validation {
    condition     = contains(["LOW_AND_ABOVE", "MEDIUM_AND_ABOVE", "HIGH"], var.nivel_confianza)
    error_message = "nivel_confianza debe ser LOW_AND_ABOVE, MEDIUM_AND_ABOVE o HIGH."
  }
}

variable "dias_retencion" {
  description = "Días que se guardan las peticiones y respuestas en BigQuery (prompt_log_retention_days)"
  type        = number
  default     = 90

  validation {
    condition     = var.dias_retencion >= 1 && var.dias_retencion <= 3650 && floor(var.dias_retencion) == var.dias_retencion
    error_message = "dias_retencion debe ser un entero entre 1 y 3650."
  }
}

variable "llave_bigquery" {
  description = "ID de la llave KMS para el dataset de registro"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_bigquery))
    error_message = "llave_bigquery debe ser el ID completo de una llave KMS."
  }
}

variable "escritores_registro" {
  description = "Miembros IAM que escriben en el registro, normalmente el agente de Vertex AI de cada proyecto (service-<número>@gcp-sa-aiplatform.iam.gserviceaccount.com)"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for m in var.escritores_registro : can(regex("^serviceAccount:", m))])
    error_message = "escritores_registro solo acepta cuentas de servicio (serviceAccount:...)."
  }
}

variable "lectores_registro" {
  description = "Miembros IAM que leen el registro para auditoría y evaluación"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for m in var.lectores_registro : can(regex("^(user|group|serviceAccount|principal|principalSet):", m))])
    error_message = "Cada lector debe ser un miembro IAM con prefijo (group:, serviceAccount:, ...); allUsers y allAuthenticatedUsers no se permiten."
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
