variable "proyecto" {
  description = "Proyecto de la plataforma compartida (<prefijo>-ai-platform)"
  type        = string
}

variable "region" {
  description = "Región de los repositorios, el bucket y los recursos de Vertex AI"
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east4"], var.region)
    error_message = "La región debe ser us-central1 o us-east4."
  }
}

variable "nombre" {
  description = "Prefijo de los recursos, por ejemplo redesaura-mlops"
  type        = string

  validation {
    # Se le agrega -pipelines al bucket, que no pasa de 63 caracteres
    condition     = can(regex("^[a-z][a-z0-9-]{1,51}[a-z0-9]$", var.nombre))
    error_message = "nombre debe tener de 3 a 53 caracteres en minúsculas, números o guiones, empezar con letra y no terminar en guion."
  }
}

variable "formatos" {
  description = "Formatos de los repositorios de Artifact Registry: DOCKER para imágenes de entrenamiento y servicio, KFP para plantillas de pipelines"
  type        = set(string)
  default     = ["DOCKER", "KFP"]

  validation {
    condition     = length(var.formatos) > 0 && alltrue([for f in var.formatos : contains(["DOCKER", "KFP", "PYTHON"], f)])
    error_message = "formatos solo acepta DOCKER, KFP y PYTHON, y no puede quedar vacío."
  }
}

variable "feature_store" {
  description = "Crea la tienda en línea de Vertex AI Feature Store; apagada porque el proveedor 6.50 no le pone llave CMEK y la política de CMEK de ai-sandbox la rechaza"
  type        = bool
  default     = false
}

variable "proyectos_feature_store" {
  description = "Proyectos que pueden conectarse por Private Service Connect a la tienda en línea; vacío deja solo el proyecto de la plataforma"
  type        = list(string)
  default     = []
}

variable "llave_artifactregistry" {
  description = "ID de la llave KMS para los repositorios de Artifact Registry"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_artifactregistry))
    error_message = "llave_artifactregistry debe ser el ID completo de una llave KMS."
  }
}

variable "llave_storage" {
  description = "ID de la llave KMS para el bucket raíz de los pipelines"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_storage))
    error_message = "llave_storage debe ser el ID completo de una llave KMS."
  }
}

variable "llave_aiplatform" {
  description = "ID de la llave KMS para el metadata store de Vertex AI"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_aiplatform))
    error_message = "llave_aiplatform debe ser el ID completo de una llave KMS."
  }
}

variable "usuarios_pipelines" {
  description = "Miembros IAM que pueden lanzar pipelines con la cuenta de servicio de pipelines"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for m in var.usuarios_pipelines : can(regex("^(user|group|serviceAccount|principal|principalSet):", m))])
    error_message = "Cada usuario debe ser un miembro IAM con prefijo (group:, serviceAccount:, ...); allUsers y allAuthenticatedUsers no se permiten."
  }
}

variable "escritores_repositorios" {
  description = "Miembros IAM que suben imágenes y plantillas a los repositorios (por ejemplo la cuenta del CI)"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for m in var.escritores_repositorios : can(regex("^(user|group|serviceAccount|principal|principalSet):", m))])
    error_message = "Cada escritor debe ser un miembro IAM con prefijo (group:, serviceAccount:, ...); allUsers y allAuthenticatedUsers no se permiten."
  }
}

variable "dias_version_no_actual" {
  description = "Días que se guardan las versiones anteriores de un artefacto del bucket de pipelines"
  type        = number
  default     = 90

  validation {
    condition     = var.dias_version_no_actual >= 1 && floor(var.dias_version_no_actual) == var.dias_version_no_actual
    error_message = "dias_version_no_actual debe ser un entero de al menos 1."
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
