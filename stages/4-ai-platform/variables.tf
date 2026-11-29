variable "prefijo_empresa" {
  description = "Prefijo corto para nombrar recursos"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{2,9}$", var.prefijo_empresa))
    error_message = "Usa de 3 a 10 caracteres en minúsculas, empezando con letra."
  }
}

variable "region" {
  description = "Región principal: clúster de GKE y lago de datos"
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east4"], var.region)
    error_message = "Solo se permiten us-central1 y us-east4."
  }
}

variable "carpeta_ai_sandbox" {
  description = "Carpeta ai-sandbox (salida carpetas[\"ai_sandbox\"] de 1-org), formato folders/<id>"
  type        = string

  validation {
    condition     = can(regex("^folders/[0-9]+$", var.carpeta_ai_sandbox))
    error_message = "carpeta_ai_sandbox debe tener el formato folders/<id>."
  }
}

variable "billing_account" {
  description = "Cuenta de facturación de los proyectos, formato XXXXXX-XXXXXX-XXXXXX"
  type        = string

  validation {
    condition     = can(regex("^[A-F0-9]{6}-[A-F0-9]{6}-[A-F0-9]{6}$", var.billing_account))
    error_message = "billing_account debe tener el formato XXXXXX-XXXXXX-XXXXXX (hexadecimal en mayúsculas)."
  }
}

variable "valores_tags" {
  description = "Valores de tags de la organización (salida valores_tags de 1-org): \"<llave>/<valor>\" => tagValues/<id>"
  type        = map(string)

  validation {
    condition     = alltrue([for t in ["sensibilidad/alta", "sensibilidad/baja"] : can(regex("^tagValues/[0-9]+$", lookup(var.valores_tags, t, "")))])
    error_message = "valores_tags debe incluir sensibilidad/alta y sensibilidad/baja con formato tagValues/<id>."
  }
}

variable "llaves_cmek" {
  description = "Llaves CMEK (salida llaves_cmek de 2-security): región => servicio => ID de llave"
  type        = map(map(string))

  validation {
    condition     = alltrue([for s in ["storage", "bigquery", "compute", "aiplatform", "artifactregistry", "pubsub"] : can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", lookup(lookup(var.llaves_cmek, var.region, {}), s, "")))])
    error_message = "llaves_cmek debe tener las llaves storage, bigquery, compute, aiplatform, artifactregistry y pubsub de la región principal."
  }
}

variable "proyecto_host" {
  description = "Proyecto host de la Shared VPC (salida proyecto_host de 3-networks)"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.proyecto_host))
    error_message = "proyecto_host debe ser un ID de proyecto válido."
  }
}

variable "red_spoke" {
  description = "VPC spoke (salida red_spoke de 3-networks): { nombre, id, self_link }"
  type = object({
    nombre    = string
    id        = string
    self_link = string
  })

  validation {
    condition     = can(regex("projects/[^/]+/global/networks/[^/]+$", var.red_spoke.self_link))
    error_message = "red_spoke.self_link debe terminar en projects/<p>/global/networks/<red>."
  }
}

variable "subredes" {
  description = "Subredes de la Shared VPC (salida subredes de 3-networks): nombre => { id, self_link, region, cidr, rangos_secundarios }"
  type = map(object({
    id                 = string
    self_link          = string
    region             = string
    cidr               = string
    rangos_secundarios = map(string)
  }))

  validation {
    condition     = alltrue([for s in ["snet-ai-platform-usc1", "snet-ai-platform-use4", "snet-ai-data-usc1"] : contains(keys(var.subredes), s)])
    error_message = "subredes debe incluir snet-ai-platform-usc1, snet-ai-platform-use4 y snet-ai-data-usc1."
  }
}

variable "rangos_control_plane_gke" {
  description = "CIDR /28 por región para el control plane de GKE (salida rangos_control_plane_gke de 3-networks)"
  type        = map(string)

  validation {
    condition     = can(cidrhost(var.rangos_control_plane_gke[var.region], 0)) && endswith(lookup(var.rangos_control_plane_gke, var.region, ""), "/28")
    error_message = "rangos_control_plane_gke debe tener un CIDR /28 para la región principal."
  }
}

variable "bloque_sandboxes" {
  description = "Bloque de subredes de los sandboxes por región (salida bloque_sandboxes de 3-networks); llega al control plane de GKE"
  type        = map(string)

  validation {
    condition     = can(cidrhost(var.bloque_sandboxes[var.region], 0))
    error_message = "bloque_sandboxes debe tener un CIDR para la región principal."
  }
}

variable "gpu_node_pools" {
  description = "Node pools de GPU del clúster compartido; escalan desde min (0 por defecto) hasta max nodos. Sin zonas usan las zonas con L4 de la región"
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
      spot             = true
    }
  }

  validation {
    condition     = alltrue([for p in values(var.gpu_node_pools) : p.min >= 0 && p.max >= p.min && p.max > 0])
    error_message = "En cada node pool min debe ser >= 0 y max >= min (y mayor que 0)."
  }
}

variable "proyecto_datos_separado" {
  description = "true crea ai-data aparte para el lago de datos y DLP. false los pone en ai-platform, para cuentas de facturación con pocos proyectos (un free trial admite 5)"
  type        = bool
  default     = true
}

variable "politica_borrado_proyectos" {
  description = "deletion_policy de ai-platform y ai-data: PREVENT impide que terraform destroy los borre; DELETE lo permite"
  type        = string
  default     = "PREVENT"

  validation {
    condition     = contains(["PREVENT", "DELETE", "ABANDON"], var.politica_borrado_proyectos)
    error_message = "politica_borrado_proyectos debe ser PREVENT, DELETE o ABANDON."
  }
}

variable "zona_gke" {
  description = "Zona del clúster compartido si se quiere zonal (la tarifa del clúster entra en el nivel gratuito de GKE); null lo crea regional en var.region"
  type        = string
  default     = null
}

variable "pool_sistema_gke" {
  description = "Tipo de máquina y máximo de nodos en total del pool de sistema del clúster compartido"
  type = object({
    machine_type = optional(string, "e2-standard-4")
    max          = optional(number, 3)
  })
  default = {}
}

variable "proteccion_borrado_gke" {
  description = "Protección contra borrado del clúster compartido; se apaga antes de un terraform destroy"
  type        = bool
  default     = true
}

variable "grupos_gke" {
  description = "Grupos que despliegan cargas en el clúster compartido (roles/container.developer en ai-platform), como group:ml@empresa.com; user: en organizaciones sin Cloud Identity"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for g in var.grupos_gke : startswith(g, "group:") || startswith(g, "user:")])
    error_message = "Cada miembro de grupos_gke debe empezar con group: o user: (user: en organizaciones sin Cloud Identity)."
  }
}

variable "prompt_log_retention_days" {
  description = "Días que se guarda el registro de peticiones y respuestas de los modelos"
  type        = number
  default     = 90

  validation {
    condition     = var.prompt_log_retention_days >= 1 && var.prompt_log_retention_days <= 3650 && floor(var.prompt_log_retention_days) == var.prompt_log_retention_days
    error_message = "prompt_log_retention_days debe ser un entero entre 1 y 3650."
  }
}

variable "lectores_curated" {
  description = "Miembros IAM que leen la zona curated; el acceso de los sandboxes lo agrega 5-sandboxes"
  type        = list(string)
  default     = []
}

variable "escritores_raw" {
  description = "Miembros IAM que suben archivos al bucket raw, sin poder leerlos"
  type        = list(string)
  default     = []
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

variable "dataset_facturacion" {
  description = "Dataset con la exportación de facturación (salida dataset_facturacion de 1-org), formato projects/<p>/datasets/<d>"
  type        = string

  validation {
    condition     = can(regex("^projects/[^/]+/datasets/[A-Za-z0-9_]+$", var.dataset_facturacion))
    error_message = "dataset_facturacion debe tener la forma projects/<p>/datasets/<d>."
  }
}

variable "region_facturacion" {
  description = "Región del dataset de facturación (la región de 1-org); ahí se crea la vista de costos"
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east4"], var.region_facturacion)
    error_message = "Solo se permiten us-central1 y us-east4."
  }

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", lookup(lookup(var.llaves_cmek, var.region_facturacion, {}), "bigquery", "")))
    error_message = "llaves_cmek debe tener la llave bigquery de region_facturacion."
  }
}

variable "crear_vista_costos" {
  description = "Crea la vista de costos; true solo cuando ya existe la tabla de la exportación de facturación en dataset_facturacion"
  type        = bool
  default     = false
}

variable "cuenta_sandboxes" {
  description = "Correo de sa-5-sandboxes (salida cuentas_por_etapa[\"5-sandboxes\"] de 0-bootstrap). Recibe permisos sobre recursos puntuales de la plataforma para conectar cada sandbox; null no da nada"
  type        = string
  default     = null

  validation {
    condition     = var.cuenta_sandboxes == null || can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z][a-z0-9-]{4,28}[a-z0-9]\\.iam\\.gserviceaccount\\.com$", var.cuenta_sandboxes))
    error_message = "cuenta_sandboxes debe ser el correo de una cuenta de servicio (<cuenta>@<proyecto>.iam.gserviceaccount.com)."
  }
}
