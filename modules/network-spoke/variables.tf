variable "proyecto" {
  description = "Proyecto host de la Shared VPC (net-hub)"
  type        = string
}

variable "prefijo" {
  description = "Prefijo para nombrar la VPC, los routers y las direcciones"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.prefijo))
    error_message = "Usa minúsculas, números o guiones, empezando con letra."
  }
}

variable "subredes" {
  description = "Subredes de la VPC spoke (nombre => región, CIDR y rangos secundarios nombre => CIDR)"
  type = map(object({
    region             = string
    cidr               = string
    rangos_secundarios = optional(map(string), {})
  }))

  validation {
    condition = alltrue(flatten([
      for s in values(var.subredes) : [for c in concat([s.cidr], values(s.rangos_secundarios)) : can(cidrnetmask(c))]
    ]))
    error_message = "Cada subred y rango secundario necesita un CIDR IPv4 válido."
  }
}

variable "regiones_nat" {
  description = "Regiones con Cloud Router y Cloud NAT"
  type        = list(string)

  validation {
    condition     = length(var.regiones_nat) > 0
    error_message = "Se necesita al menos una región con Cloud NAT."
  }
}

variable "rango_psa" {
  description = "Rango reservado para Private Service Access (Vector Search, Cloud SQL y otros servicios administrados)"
  type        = string

  validation {
    condition     = can(cidrnetmask(var.rango_psa)) && tonumber(split("/", var.rango_psa)[1]) <= 24
    error_message = "rango_psa debe ser un CIDR IPv4 de /24 o más grande."
  }
}

variable "ip_psc_apis" {
  description = "IP interna del endpoint Private Service Connect hacia las APIs de Google"
  type        = string

  validation {
    condition     = can(cidrnetmask("${var.ip_psc_apis}/32"))
    error_message = "ip_psc_apis debe ser una IPv4."
  }
}

variable "hub_ncc" {
  description = "ID del hub de Network Connectivity Center al que se une la spoke"
  type        = string
}

variable "rangos_internos" {
  description = "Rangos de Google Cloud y on-premises que pueden entrar a la VPC"
  type        = list(string)

  validation {
    condition     = alltrue([for r in var.rangos_internos : can(cidrnetmask(r))])
    error_message = "Cada rango debe ser un CIDR IPv4 válido."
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
