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

  validation {
    condition = alltrue([
      for r in var.rangos_internos : anytrue([
        for b in ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"] :
        try(tonumber(split("/", r)[1]) >= tonumber(split("/", b)[1]) && cidrhost("${split("/", r)[0]}/${split("/", b)[1]}", 0) == cidrhost(b, 0), false)
      ])
    ])
    error_message = "rangos_internos solo admite rangos dentro de 10.0.0.0/8, 172.16.0.0/12 o 192.168.0.0/16."
  }
}

variable "rangos_sandboxes" {
  description = "Bloques de los que 5-sandboxes saca las subredes de cada equipo; el tráfico entre sandboxes se bloquea"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for r in var.rangos_sandboxes : can(cidrnetmask(r))])
    error_message = "Cada bloque debe ser un CIDR IPv4 válido."
  }
}

variable "subredes_sin_acceso_sandbox" {
  description = "Subredes a las que los sandboxes no llegan por la red (llegan a los datos por las APIs de Google)"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for n in var.subredes_sin_acceso_sandbox : contains(keys(var.subredes), n)])
    error_message = "Cada nombre debe ser una subred de var.subredes."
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
