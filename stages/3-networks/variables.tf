variable "prefijo_empresa" {
  description = "Prefijo corto para nombrar recursos"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{2,9}$", var.prefijo_empresa))
    error_message = "Usa de 3 a 10 caracteres en minúsculas, empezando con letra."
  }
}

variable "proyecto_host" {
  description = "Proyecto net-hub, host de la Shared VPC (salida proyectos[\"net-hub\"] de 1-org)"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.proyecto_host))
    error_message = "proyecto_host debe ser un ID de proyecto válido."
  }
}

variable "region" {
  description = "Región principal; ahí termina la HA VPN"
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east4"], var.region)
    error_message = "Solo se permiten us-central1 y us-east4."
  }
}

variable "habilitar_vpn" {
  description = "Crea la HA VPN hacia on-premises. Se deja en false hasta tener las IP públicas on-premises y la PSK cargada"
  type        = bool
  default     = false
}

variable "ips_peer_vpn" {
  description = "Las dos IP públicas del gateway VPN on-premises"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for ip in var.ips_peer_vpn : can(regex("^(\\d{1,3}\\.){3}\\d{1,3}$", ip)) && can(cidrnetmask("${ip}/32"))])
    error_message = "Cada IP del peer debe ser una IPv4."
  }

  validation {
    condition     = !var.habilitar_vpn || (length(var.ips_peer_vpn) == 2 && length(distinct(var.ips_peer_vpn)) == 2)
    error_message = "Con habilitar_vpn = true hacen falta dos IP distintas del peer."
  }
}

variable "secreto_psk_vpn" {
  description = "ID del secreto con la PSK de la VPN (salida secretos[\"vpn-psk\"] de 2-security)"
  type        = string
  default     = null

  validation {
    condition     = var.secreto_psk_vpn == null || can(regex("^projects/[^/]+/secrets/[^/]+$", var.secreto_psk_vpn))
    error_message = "secreto_psk_vpn debe tener el formato projects/<proyecto>/secrets/<nombre>."
  }

  validation {
    condition     = !var.habilitar_vpn || var.secreto_psk_vpn != null
    error_message = "Con habilitar_vpn = true hace falta secreto_psk_vpn."
  }
}

variable "dominio_onprem" {
  description = "Dominio DNS on-premises con punto final; null no crea la zona de reenvío"
  type        = string
  default     = null
}

variable "resolutores_onprem" {
  description = "IP de los resolutores DNS on-premises"
  type        = list(string)
  default     = []
}

variable "rangos_onprem" {
  description = "Rangos de la red on-premises; no pueden traslaparse con el plan IP"
  type        = list(string)
  default     = ["172.16.0.0/16"]

  validation {
    condition     = alltrue([for r in var.rangos_onprem : can(cidrnetmask(r))])
    error_message = "Cada rango debe ser un CIDR IPv4."
  }
}

variable "owner" {
  description = "Dueño de los recursos (etiqueta)"
  type        = string
  default     = "plataforma"
}

variable "cost_center" {
  description = "Centro de costos (etiqueta)"
  type        = string
  default     = "ti-ia"
}
