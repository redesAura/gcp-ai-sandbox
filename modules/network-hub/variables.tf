variable "proyecto" {
  description = "Proyecto host de la Shared VPC (net-hub)"
  type        = string
}

variable "prefijo" {
  description = "Prefijo para nombrar la VPC, el hub de NCC y las zonas DNS"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.prefijo))
    error_message = "Usa minúsculas, números o guiones, empezando con letra."
  }
}

variable "subredes" {
  description = "Subredes de la VPC hub (nombre => región y CIDR)"
  type = map(object({
    region = string
    cidr   = string
  }))

  validation {
    condition     = alltrue([for s in values(var.subredes) : can(cidrnetmask(s.cidr))])
    error_message = "Cada subred necesita un CIDR IPv4 válido."
  }
}

variable "rangos_internos" {
  description = "Rangos de Google Cloud y on-premises que pueden entrar a la VPC"
  type        = list(string)

  validation {
    condition     = alltrue([for r in var.rangos_internos : can(cidrnetmask(r))])
    error_message = "Cada rango debe ser un CIDR IPv4 válido."
  }
}

variable "red_spoke" {
  description = "self_link de la VPC spoke; ve las zonas de googleapis que apuntan al endpoint PSC y resuelve dominio_onprem por peering DNS hacia el hub"
  type        = string
}

variable "ip_psc_apis" {
  description = "IP del endpoint Private Service Connect hacia las APIs de Google (vive en la VPC spoke)"
  type        = string

  validation {
    condition     = can(cidrnetmask("${var.ip_psc_apis}/32"))
    error_message = "ip_psc_apis debe ser una IPv4."
  }
}

variable "dominio_onprem" {
  description = "Dominio DNS on-premises con punto final, por ejemplo corp.empresa.com.; null no crea la zona de reenvío"
  type        = string
  default     = null

  validation {
    condition     = var.dominio_onprem == null || can(regex("^([a-z0-9-]+\\.)+$", var.dominio_onprem))
    error_message = "dominio_onprem debe terminar en punto, por ejemplo corp.empresa.com."
  }
}

variable "resolutores_onprem" {
  description = "IP de los resolutores DNS on-premises a los que se reenvía dominio_onprem"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for ip in var.resolutores_onprem : can(cidrnetmask("${ip}/32"))])
    error_message = "Cada resolutor debe ser una IPv4."
  }

  validation {
    condition     = var.dominio_onprem == null || length(var.resolutores_onprem) > 0
    error_message = "Si se define dominio_onprem hace falta al menos un resolutor."
  }
}

variable "etiquetas" {
  description = "Etiquetas obligatorias para los recursos que las aceptan"
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.etiquetas), k)])
    error_message = "Faltan etiquetas obligatorias: team, owner, cost_center, expires, managed_by."
  }
}
