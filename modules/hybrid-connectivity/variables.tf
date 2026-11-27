variable "proyecto" {
  description = "Proyecto donde viven la VPN y el router (net-hub)"
  type        = string
}

variable "prefijo" {
  description = "Prefijo para nombrar el gateway, el router y los túneles"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.prefijo))
    error_message = "Usa minúsculas, números o guiones, empezando con letra."
  }
}

variable "region" {
  description = "Región de la HA VPN"
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east4"], var.region)
    error_message = "Solo se permiten us-central1 y us-east4."
  }
}

variable "red" {
  description = "self_link de la VPC donde termina la VPN (la VPC hub)"
  type        = string
}

variable "hub_ncc" {
  description = "ID del hub de NCC; los túneles se unen como spoke híbrido para que la spoke reciba las rutas on-premises"
  type        = string
}

variable "ips_peer" {
  description = "Las dos IP públicas del gateway on-premises"
  type        = list(string)

  validation {
    condition     = length(var.ips_peer) == 2 && alltrue([for ip in var.ips_peer : can(regex("^(\\d{1,3}\\.){3}\\d{1,3}$", ip)) && can(cidrnetmask("${ip}/32"))])
    error_message = "ips_peer debe tener exactamente dos IPv4."
  }

  validation {
    condition     = length(distinct(var.ips_peer)) == length(var.ips_peer)
    error_message = "Las dos IP del peer deben ser distintas."
  }
}

variable "secreto_psk" {
  description = "ID del secreto de Secret Manager con la llave precompartida (salida secretos[\"vpn-psk\"] de 2-security)"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/secrets/[^/]+$", var.secreto_psk))
    error_message = "secreto_psk debe tener el formato projects/<proyecto>/secrets/<nombre>."
  }
}

variable "asn_router" {
  description = "ASN privado del Cloud Router"
  type        = number
  default     = 64512
}

variable "asn_peer" {
  description = "ASN del router on-premises"
  type        = number
  default     = 65001
}

variable "sesiones_bgp" {
  description = "Una sesión BGP por túnel: rango /30 del lado de Google e IP del peer"
  type = list(object({
    rango_local = string
    ip_peer     = string
  }))
  default = [
    { rango_local = "169.254.0.1/30", ip_peer = "169.254.0.2" },
    { rango_local = "169.254.1.1/30", ip_peer = "169.254.1.2" },
  ]

  validation {
    condition     = length(var.sesiones_bgp) == 2
    error_message = "HA VPN usa dos túneles, uno por interfaz del gateway."
  }

  validation {
    condition     = alltrue([for s in var.sesiones_bgp : can(cidrnetmask(s.rango_local)) && endswith(s.rango_local, "/30") && startswith(s.rango_local, "169.254.")])
    error_message = "Cada sesión BGP usa un /30 dentro de 169.254.0.0/16."
  }
}

variable "rangos_anunciados" {
  description = "Rangos que el Cloud Router anuncia a on-premises además de las subredes del hub (CIDR => descripción)"
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for r in keys(var.rangos_anunciados) : can(cidrnetmask(r))])
    error_message = "Cada rango anunciado debe ser un CIDR IPv4."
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
