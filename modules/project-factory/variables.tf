variable "project_id" {
  description = "ID del proyecto"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id debe tener de 6 a 30 caracteres [a-z0-9-], empezar con letra y no terminar en guion."
  }
}

variable "nombre" {
  description = "Nombre visible del proyecto; si es null se usa project_id"
  type        = string
  default     = null

  validation {
    condition     = var.nombre == null || can(regex("^[a-zA-Z0-9 '\"!-]{4,30}$", var.nombre))
    error_message = "nombre debe tener de 4 a 30 caracteres: letras, números, espacios, comillas, guiones o signos de exclamación."
  }
}

variable "carpeta" {
  description = "Carpeta donde se crea el proyecto, en formato folders/<id>"
  type        = string

  validation {
    condition     = can(regex("^folders/[0-9]+$", var.carpeta))
    error_message = "carpeta debe tener el formato folders/<id>."
  }
}

variable "billing_account" {
  description = "Cuenta de facturación, en formato XXXXXX-XXXXXX-XXXXXX"
  type        = string

  validation {
    condition     = can(regex("^[A-F0-9]{6}-[A-F0-9]{6}-[A-F0-9]{6}$", var.billing_account))
    error_message = "billing_account debe tener el formato XXXXXX-XXXXXX-XXXXXX (hexadecimal en mayúsculas)."
  }
}

variable "etiquetas" {
  description = "Etiquetas del proyecto; deben incluir team, owner, cost_center, expires y managed_by"
  type        = map(string)

  validation {
    condition     = alltrue([for e in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.etiquetas), e)])
    error_message = "etiquetas debe incluir team, owner, cost_center, expires y managed_by."
  }

  validation {
    condition     = alltrue([for k, v in var.etiquetas : can(regex("^[a-z][a-z0-9_-]{0,62}$", k)) && can(regex("^[a-z0-9_-]{0,63}$", v))])
    error_message = "Las llaves y valores de etiquetas solo admiten [a-z0-9_-], hasta 63 caracteres; las llaves empiezan con letra."
  }
}

variable "apis" {
  description = "APIs a activar en el proyecto, como compute.googleapis.com"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for a in var.apis : endswith(a, ".googleapis.com")])
    error_message = "Cada API debe terminar en .googleapis.com."
  }
}

variable "identidades" {
  description = "Servicios cuyo agente de servicio debe existir antes de dar permisos CMEK; cada uno debe estar en apis"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for s in var.identidades : contains(var.apis, s)])
    error_message = "Cada servicio en identidades debe estar también en apis."
  }
}

variable "proyecto_host" {
  description = "Proyecto host de Shared VPC; si es null el proyecto no se conecta"
  type        = string
  default     = null
}

variable "subredes" {
  description = "Subredes del host que usa el proyecto: nombre => id o self_link (projects/<p>/regions/<r>/subnetworks/<n>)"
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for s in values(var.subredes) : can(regex("projects/[^/]+/regions/[^/]+/subnetworks/[^/]+$", s))])
    error_message = "Cada subred debe ser un id o self_link que termine en projects/<p>/regions/<r>/subnetworks/<n>."
  }

  validation {
    condition     = length(var.subredes) == 0 || var.proyecto_host != null
    error_message = "subredes requiere proyecto_host."
  }
}

variable "politica_borrado" {
  description = "deletion_policy del proyecto: PREVENT, DELETE o ABANDON"
  type        = string
  default     = "PREVENT"

  validation {
    condition     = contains(["PREVENT", "DELETE", "ABANDON"], var.politica_borrado)
    error_message = "politica_borrado debe ser PREVENT, DELETE o ABANDON."
  }
}
