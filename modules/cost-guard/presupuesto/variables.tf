variable "billing_account" {
  description = "Cuenta de facturación, en formato XXXXXX-XXXXXX-XXXXXX"
  type        = string

  validation {
    condition     = can(regex("^[A-F0-9]{6}-[A-F0-9]{6}-[A-F0-9]{6}$", var.billing_account))
    error_message = "billing_account debe tener el formato XXXXXX-XXXXXX-XXXXXX (hexadecimal en mayúsculas)."
  }
}

variable "proyecto" {
  description = "ID del proyecto del sandbox; la función de apagado lo lee del final del nombre del presupuesto"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.proyecto))
    error_message = "proyecto debe ser un ID de proyecto válido."
  }
}

variable "numero_proyecto" {
  description = "Número del proyecto del sandbox, para filtrar el gasto"
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.numero_proyecto))
    error_message = "numero_proyecto debe ser numérico."
  }
}

variable "monto_usd" {
  description = "Presupuesto mensual en la moneda de la cuenta de facturación (el nombre se mantiene por compatibilidad con monthly_budget_usd de 5-sandboxes)"
  type        = number

  validation {
    condition     = var.monto_usd > 0 && floor(var.monto_usd) == var.monto_usd
    error_message = "monto_usd debe ser un entero mayor que 0."
  }
}

variable "moneda" {
  description = "Código ISO 4217 de la moneda del monto; null usa la de la cuenta de facturación, la única que acepta la API"
  type        = string
  default     = null

  validation {
    condition     = var.moneda == null || can(regex("^[A-Z]{3}$", var.moneda))
    error_message = "moneda debe ser un código ISO 4217 de tres letras en mayúsculas, por ejemplo USD o MXN."
  }
}

variable "umbrales" {
  description = "Fracciones del presupuesto que generan aviso; al 1.0 la función apaga el sandbox"
  type        = list(number)
  default     = [0.5, 0.8, 1.0]

  validation {
    condition     = length(var.umbrales) > 0 && alltrue([for u in var.umbrales : u > 0 && u <= 10])
    error_message = "Cada umbral debe ser mayor que 0 y como máximo 10."
  }

  validation {
    condition     = contains(var.umbrales, 1.0)
    error_message = "umbrales debe incluir 1.0, el punto en que se apaga el sandbox."
  }
}

variable "topico" {
  description = "ID del tópico de cost-guard (projects/<p>/topics/<t>)"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/topics/[^/]+$", var.topico))
    error_message = "topico debe tener la forma projects/<p>/topics/<t>."
  }
}

variable "nombre_visible" {
  description = "Nombre visible del presupuesto; debe terminar con el ID del proyecto. Si es null se usa \"presupuesto <proyecto>\""
  type        = string
  default     = null

  validation {
    condition     = var.nombre_visible == null || try(length(var.nombre_visible) <= 60 && (var.nombre_visible == var.proyecto || endswith(var.nombre_visible, " ${var.proyecto}")), false)
    error_message = "nombre_visible debe tener hasta 60 caracteres y terminar con un espacio y el ID del proyecto (o ser el ID)."
  }
}

variable "canales_notificacion" {
  description = "Canales de Cloud Monitoring que reciben además los avisos de umbral, por ejemplo un correo del equipo"
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.canales_notificacion) <= 5 && alltrue([for c in var.canales_notificacion : can(regex("^projects/[^/]+/notificationChannels/[^/]+$", c))])
    error_message = "Hasta 5 canales con la forma projects/<p>/notificationChannels/<id>."
  }
}
