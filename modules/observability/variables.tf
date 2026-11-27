variable "proyecto" {
  description = "Proyecto donde viven el tablero, la alerta, el SLO y la vista de costos, normalmente <prefijo>-ai-platform"
  type        = string
}

variable "numero_proyecto" {
  description = "Número del proyecto, para el agente de notificaciones de Cloud Monitoring"
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.numero_proyecto))
    error_message = "numero_proyecto debe ser numérico."
  }
}

variable "region" {
  description = "Región del dataset de costos; debe ser la del dataset de facturación"
  type        = string
  default     = "us-central1"
}

variable "nombre" {
  description = "Prefijo de los recursos, por ejemplo redesaura-plataforma"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,38}[a-z0-9]$", var.nombre))
    error_message = "nombre debe tener de 4 a 40 caracteres en minúsculas, números o guiones, empezar con letra y no terminar en guion."
  }
}

variable "topico_cost_guard" {
  description = "ID del tópico de cost-guard (projects/<p>/topics/<t>) al que se manda la alerta de GPU ociosa"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/topics/[^/]+$", var.topico_cost_guard))
    error_message = "topico_cost_guard debe tener la forma projects/<p>/topics/<t>."
  }
}

variable "canales_adicionales" {
  description = "Canales de Cloud Monitoring que también reciben la alerta de GPU ociosa, por ejemplo el correo de plataforma"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.canales_adicionales : can(regex("^projects/[^/]+/notificationChannels/[^/]+$", c))])
    error_message = "Cada canal debe tener la forma projects/<p>/notificationChannels/<id>."
  }
}

variable "umbral_gpu_ociosa" {
  description = "Uso de GPU (%) por debajo del cual una VM se considera ociosa"
  type        = number
  default     = 5

  validation {
    condition     = var.umbral_gpu_ociosa > 0 && var.umbral_gpu_ociosa < 100
    error_message = "umbral_gpu_ociosa debe estar entre 0 y 100."
  }
}

variable "minutos_inactividad" {
  description = "Minutos con la GPU ociosa antes de alertar y apagar"
  type        = number
  default     = 60

  validation {
    condition     = var.minutos_inactividad >= 5 && var.minutos_inactividad <= 1440 && floor(var.minutos_inactividad) == var.minutos_inactividad
    error_message = "minutos_inactividad debe ser un entero entre 5 y 1440."
  }
}

variable "objetivo_slo" {
  description = "Objetivo mensual de disponibilidad de la plataforma compartida"
  type        = number
  default     = 0.995

  validation {
    condition     = var.objetivo_slo > 0.9 && var.objetivo_slo < 1
    error_message = "objetivo_slo debe estar entre 0.9 y 1 (sin incluir 1)."
  }
}

variable "dataset_facturacion" {
  description = "Dataset con la exportación de facturación, salida dataset_facturacion de 1-org (projects/<p>/datasets/<d>)"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/datasets/[A-Za-z0-9_]+$", var.dataset_facturacion))
    error_message = "dataset_facturacion debe tener la forma projects/<p>/datasets/<d>."
  }
}

variable "billing_account" {
  description = "Cuenta de facturación, en formato XXXXXX-XXXXXX-XXXXXX; da el nombre por defecto de la tabla exportada"
  type        = string

  validation {
    condition     = can(regex("^[A-F0-9]{6}-[A-F0-9]{6}-[A-F0-9]{6}$", var.billing_account))
    error_message = "billing_account debe tener el formato XXXXXX-XXXXXX-XXXXXX (hexadecimal en mayúsculas)."
  }
}

variable "crear_vista_costos" {
  description = "Crea la vista de costos; se activa cuando ya existe la tabla de la exportación de facturación"
  type        = bool
  default     = false
}

variable "tabla_facturacion" {
  description = "Tabla de la exportación estándar; si es null se usa gcp_billing_export_v1_<cuenta con guiones bajos>, el nombre que crea Google"
  type        = string
  default     = null

  validation {
    condition     = var.tabla_facturacion == null || can(regex("^[A-Za-z0-9_]+$", var.tabla_facturacion))
    error_message = "tabla_facturacion solo admite letras, números y guiones bajos."
  }
}

variable "llave_bigquery" {
  description = "ID de la llave CMEK de bigquery para el dataset de costos"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_bigquery))
    error_message = "llave_bigquery debe ser el ID completo de una llave de Cloud KMS."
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
