variable "proyecto" {
  description = "Proyecto donde corren los trabajos de Sensitive Data Protection (<prefijo>-ai-data)"
  type        = string
}

variable "region" {
  description = "Región de las plantillas, los disparadores y el dataset de hallazgos"
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east4"], var.region)
    error_message = "La región debe ser us-central1 o us-east4."
  }
}

variable "bucket_raw" {
  description = "Bucket de la zona raw, el que se inspecciona y anonimiza"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]$", var.bucket_raw))
    error_message = "bucket_raw debe ser un nombre de bucket, sin gs://."
  }
}

variable "bucket_curated" {
  description = "Bucket de la zona curated, donde se escribe la copia anonimizada"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]$", var.bucket_curated))
    error_message = "bucket_curated debe ser un nombre de bucket, sin gs://."
  }
}

variable "dataset_hallazgos" {
  description = "ID del dataset de BigQuery que se crea para los hallazgos"
  type        = string
  default     = "dlp_hallazgos"

  validation {
    condition     = can(regex("^[A-Za-z0-9_]+$", var.dataset_hallazgos)) && length(var.dataset_hallazgos) <= 1024
    error_message = "dataset_hallazgos solo puede tener letras, números y guiones bajos."
  }
}

variable "llave_bigquery" {
  description = "ID de la llave KMS para el dataset de hallazgos"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_bigquery))
    error_message = "llave_bigquery debe ser el ID completo de una llave KMS."
  }
}

variable "tipos_info" {
  description = "infoTypes de Sensitive Data Protection que se buscan y enmascaran"
  type        = list(string)
  default = [
    "EMAIL_ADDRESS",
    "PHONE_NUMBER",
    "PERSON_NAME",
    "CREDIT_CARD_NUMBER",
    "MEXICO_CURP_NUMBER",
    "MEXICO_PASSPORT",
    "IP_ADDRESS",
    "STREET_ADDRESS",
  ]

  validation {
    condition     = length(var.tipos_info) > 0 && alltrue([for t in var.tipos_info : can(regex("^[A-Z][A-Z0-9_]*$", t))])
    error_message = "tipos_info necesita al menos un infoType, en mayúsculas y con guiones bajos (por ejemplo EMAIL_ADDRESS)."
  }
}

variable "horario" {
  description = "Cada cuánto corren los disparadores, en segundos con sufijo s"
  type        = string
  default     = "86400s" # 24 h

  validation {
    condition     = can(regex("^[0-9]+s$", var.horario)) && tonumber(trimsuffix(var.horario, "s")) >= 86400 && tonumber(trimsuffix(var.horario, "s")) <= 5184000
    error_message = "horario debe estar entre 1 y 60 días (86400s a 5184000s)."
  }
}

variable "etiquetas" {
  description = "Etiquetas del dataset de hallazgos"
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.etiquetas), k)])
    error_message = "Las etiquetas deben incluir team, owner, cost_center, expires y managed_by."
  }
}
