variable "proyecto" {
  description = "Proyecto de servicio donde vive el clúster"
  type        = string
}

variable "nombre" {
  description = "Nombre del clúster; también se usa para la cuenta de servicio de los nodos"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{3,22}[a-z0-9]$", var.nombre))
    error_message = "El nombre debe tener 5 a 24 caracteres [a-z0-9-], empezar con letra y no terminar en guion."
  }
}

variable "region" {
  description = "Región del clúster; también la de un clúster zonal"
  type        = string
}

variable "zona" {
  description = "Zona para un clúster zonal, cuya tarifa entra en el nivel gratuito de GKE; null crea un clúster regional"
  type        = string
  default     = null

  validation {
    condition     = var.zona == null || startswith(coalesce(var.zona, "-"), "${var.region}-")
    error_message = "zona debe estar en la región del clúster (por ejemplo us-central1-a)."
  }
}

variable "pool_sistema" {
  description = "Tipo de máquina y máximo de nodos en total del pool de sistema"
  type = object({
    machine_type = optional(string, "e2-standard-4")
    max          = optional(number, 3)
  })
  default = {}

  validation {
    condition     = var.pool_sistema.max >= 1
    error_message = "pool_sistema.max debe ser al menos 1."
  }
}

variable "red" {
  description = "self_link de la VPC compartida en el proyecto host"
  type        = string
}

variable "subred" {
  description = "self_link de la subred compartida en el proyecto host"
  type        = string
}

variable "rango_pods" {
  description = "Nombre del rango secundario de la subred para pods"
  type        = string
}

variable "rango_services" {
  description = "Nombre del rango secundario de la subred para services"
  type        = string
}

variable "rango_control_plane" {
  description = "CIDR /28 reservado para el control plane privado"
  type        = string

  validation {
    condition     = can(cidrhost(var.rango_control_plane, 0)) && endswith(var.rango_control_plane, "/28")
    error_message = "rango_control_plane debe ser un CIDR /28."
  }
}

variable "redes_autorizadas" {
  description = "Redes internas que pueden llegar al endpoint privado del control plane, como nombre => CIDR"
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for cidr in values(var.redes_autorizadas) : can(cidrhost(cidr, 0)) && cidr != "0.0.0.0/0"])
    error_message = "Cada red autorizada debe ser un CIDR válido y distinto de 0.0.0.0/0."
  }
}

variable "llave_compute" {
  description = "ID de la llave CMEK de compute; cifra los discos de arranque y los secretos de etcd"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.llave_compute))
    error_message = "llave_compute debe ser el ID completo de una llave de Cloud KMS."
  }
}

variable "canal_versiones" {
  description = "Canal de versiones de GKE"
  type        = string
  default     = "REGULAR"

  validation {
    condition     = contains(["RAPID", "REGULAR", "STABLE"], var.canal_versiones)
    error_message = "canal_versiones debe ser RAPID, REGULAR o STABLE."
  }
}

variable "proteccion_borrado" {
  description = "Protección contra borrado del clúster"
  type        = bool
  default     = true
}

variable "gpu_node_pools" {
  description = "Node pools de GPU por nombre; escalan desde min (0 por defecto) hasta max nodos en total"
  type = map(object({
    machine_type      = string
    accelerator_type  = optional(string)
    accelerator_count = optional(number, 1)
    min               = optional(number, 0)
    max               = number
    spot              = optional(bool, true)
    zonas             = optional(list(string))
  }))
  default = {
    l4 = {
      machine_type     = "g2-standard-8"
      accelerator_type = "nvidia-l4"
      max              = 8
    }
    a100 = {
      machine_type     = "a2-highgpu-1g"
      accelerator_type = "nvidia-tesla-a100"
      max              = 2
    }
  }

  validation {
    condition     = alltrue([for p in values(var.gpu_node_pools) : p.min >= 0 && p.max >= p.min && p.max > 0])
    error_message = "En cada node pool min debe ser >= 0 y max >= min (y mayor que 0)."
  }

  validation {
    condition     = alltrue([for p in values(var.gpu_node_pools) : p.accelerator_count >= 1])
    error_message = "accelerator_count debe ser al menos 1."
  }

  validation {
    condition     = alltrue([for nombre in keys(var.gpu_node_pools) : can(regex("^[a-z][a-z0-9-]{0,30}$", nombre))])
    error_message = "Los nombres de node pool deben ser [a-z0-9-], empezar con letra y tener máximo 31 caracteres."
  }
}

variable "etiquetas" {
  description = "Etiquetas para el clúster y los nodos"
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(var.etiquetas), k)])
    error_message = "Las etiquetas deben incluir team, owner, cost_center, expires y managed_by."
  }
}
