variable "prefijo_empresa" {
  description = "Prefijo corto para nombrar recursos"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{2,9}$", var.prefijo_empresa))
    error_message = "Usa de 3 a 10 caracteres en minúsculas, empezando con letra."
  }
}

variable "region" {
  description = "Región de los sandboxes: subred, cuotas de GPU y servicios"
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east4"], var.region)
    error_message = "Solo se permiten us-central1 y us-east4."
  }
}

variable "zona" {
  description = "Zona de Workbench y TPU dentro de la región"
  type        = string
  default     = "us-central1-a"

  validation {
    condition     = startswith(var.zona, "${var.region}-") && can(regex("^[a-z]+-[a-z]+[0-9]+-[a-z]$", var.zona))
    error_message = "zona debe ser una zona de la región, por ejemplo us-central1-a."
  }
}

variable "directorio_equipos" {
  description = "Carpeta con los archivos <equipo>.yaml, relativa a la etapa"
  type        = string
  default     = "teams"
}

variable "proyecto_cuota" {
  description = "Proyecto al que se cobran las llamadas a Billing Budgets de los presupuestos (proyecto_semilla de 0-bootstrap)"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.proyecto_cuota))
    error_message = "proyecto_cuota debe ser un ID de proyecto válido."
  }
}

variable "contacto_cuotas" {
  description = "Correo de plataforma que Cloud Quotas usa como contacto en las solicitudes de cuota de GPU de los sandboxes"
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[a-z]{2,}$", var.contacto_cuotas))
    error_message = "contacto_cuotas debe ser un correo."
  }
}

variable "carpeta_equipos" {
  description = "Carpeta equipos dentro de ai-sandbox, donde viven los proyectos de los sandboxes (salida carpetas[\"equipos\"] de 1-org), formato folders/<id>"
  type        = string

  validation {
    condition     = can(regex("^folders/[0-9]+$", var.carpeta_equipos))
    error_message = "carpeta_equipos debe tener el formato folders/<id>."
  }
}

variable "billing_account" {
  description = "Cuenta de facturación de los sandboxes, formato XXXXXX-XXXXXX-XXXXXX"
  type        = string

  validation {
    condition     = can(regex("^[A-F0-9]{6}-[A-F0-9]{6}-[A-F0-9]{6}$", var.billing_account))
    error_message = "billing_account debe tener el formato XXXXXX-XXXXXX-XXXXXX (hexadecimal en mayúsculas)."
  }
}

variable "default_sandbox_budget_usd" {
  description = "Presupuesto mensual si el archivo de equipo no trae monthly_budget_usd (la política lo exige; esto es solo un respaldo)"
  type        = number
  default     = 2000

  validation {
    condition     = var.default_sandbox_budget_usd > 0 && floor(var.default_sandbox_budget_usd) == var.default_sandbox_budget_usd
    error_message = "default_sandbox_budget_usd debe ser un entero mayor que 0."
  }
}

variable "maquina_workbench" {
  description = "Tipo de máquina de las instancias de Workbench de los sandboxes"
  type        = string
  default     = "e2-standard-4"
}

variable "disco_datos_workbench_gb" {
  description = "Tamaño en GB del disco de datos de cada Workbench; los discos se cobran aunque la instancia esté apagada"
  type        = number
  default     = 100
}

variable "solicitar_cuotas_gpu" {
  description = "Crea las preferencias de cuota de GPU de cada sandbox. En una cuenta de free trial no se puede pedir cuota de GPU, así que va en false"
  type        = bool
  default     = true
}

variable "miembro_unico_equipos" {
  description = "Solo para organizaciones sin Cloud Identity: miembro IAM (user:correo) que reemplaza a owner_group y a todos los grupos de los archivos de equipo. null usa los grupos de cada archivo"
  type        = string
  default     = null

  validation {
    condition     = var.miembro_unico_equipos == null || can(regex("^(user|group):[a-z0-9._%+-]+@[a-z0-9.-]+\\.[a-z]{2,}$", coalesce(var.miembro_unico_equipos, "-")))
    error_message = "miembro_unico_equipos debe ser null o un miembro como user:persona@dominio.com."
  }
}

variable "workbench_idle_minutes" {
  description = "Minutos de inactividad antes de apagar la instancia de Workbench"
  type        = number
  default     = 60

  validation {
    condition     = var.workbench_idle_minutes >= 10 && floor(var.workbench_idle_minutes) == var.workbench_idle_minutes
    error_message = "workbench_idle_minutes debe ser un entero de al menos 10."
  }
}

variable "roles_por_perfil" {
  description = "Roles de cada perfil dentro del sandbox (salida roles_por_perfil de 1-org)"
  type        = map(list(string))

  validation {
    condition     = alltrue([for p in ["cientifico_datos", "ingeniero_ml", "lider_equipo", "revisor"] : contains(keys(var.roles_por_perfil), p)])
    error_message = "roles_por_perfil debe incluir cientifico_datos, ingeniero_ml, lider_equipo y revisor."
  }

  validation {
    condition     = alltrue(flatten([for roles in values(var.roles_por_perfil) : [for r in roles : startswith(r, "roles/")]]))
    error_message = "Cada rol de roles_por_perfil debe empezar con roles/."
  }
}

variable "llaves_cmek" {
  description = "Llaves CMEK (salida llaves_cmek de 2-security): región => servicio => ID de llave"
  type        = map(map(string))

  validation {
    condition     = alltrue([for s in ["storage", "bigquery", "compute", "aiplatform", "run"] : can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", lookup(lookup(var.llaves_cmek, var.region, {}), s, "")))])
    error_message = "llaves_cmek debe tener las llaves storage, bigquery, compute, aiplatform y run de la región."
  }
}

variable "perimetro_vpc_sc" {
  description = "Perímetro de VPC-SC (salida perimetro_vpc_sc de 2-security), formato accessPolicies/<id>/servicePerimeters/<nombre>"
  type        = string

  validation {
    condition     = can(regex("^accessPolicies/[0-9]+/servicePerimeters/[A-Za-z0-9_]+$", var.perimetro_vpc_sc))
    error_message = "perimetro_vpc_sc debe tener el formato accessPolicies/<id>/servicePerimeters/<nombre>."
  }
}

variable "vpc_sc_modo_prueba" {
  description = "Igual que vpc_sc_modo_prueba de 2-security: true agrega los proyectos a la configuración dry-run del perímetro"
  type        = bool
  default     = false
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
    condition     = can(regex("^projects/[^/]+/global/networks/[^/]+$", var.red_spoke.id))
    error_message = "red_spoke.id debe tener la forma projects/<p>/global/networks/<red>."
  }
}

variable "bloque_sandboxes" {
  description = "Bloque por región del que sale un /22 por equipo (salida bloque_sandboxes de 3-networks)"
  type        = map(string)

  validation {
    condition     = endswith(lookup(var.bloque_sandboxes, var.region, ""), "/17") && can(cidrhost(var.bloque_sandboxes[var.region], 0))
    error_message = "bloque_sandboxes debe tener un CIDR /17 para la región."
  }
}

variable "proyecto_ai_platform" {
  description = "ID del proyecto ai-platform (salida proyectos[\"ai-platform\"].id de 4-ai-platform)"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.proyecto_ai_platform))
    error_message = "proyecto_ai_platform debe ser un ID de proyecto válido."
  }
}

variable "lago_datos" {
  description = "Lago de datos (salida lago_datos de 4-ai-platform): { proyecto, buckets, datasets }; solo se usa buckets.curated"
  type = object({
    proyecto = string
    buckets  = map(string)
  })

  validation {
    condition     = contains(keys(var.lago_datos.buckets), "curated")
    error_message = "lago_datos debe tener buckets.curated."
  }
}

variable "repositorios" {
  description = "Repositorios de Artifact Registry (salida repositorios de 4-ai-platform): formato => ID; se usa docker"
  type        = map(string)

  validation {
    condition     = can(regex("^projects/[^/]+/locations/[^/]+/repositories/[^/]+$", lookup(var.repositorios, "docker", "")))
    error_message = "repositorios debe tener docker con la forma projects/<p>/locations/<r>/repositories/<nombre>."
  }
}

variable "urls_repositorios" {
  description = "Dirección de los repositorios de Artifact Registry (salida urls_repositorios de 4-ai-platform): formato => <región>-<formato>.pkg.dev/<proyecto>/<repo>; se usa docker"
  type        = map(string)

  validation {
    condition     = can(regex("^[a-z0-9-]+-docker\\.pkg\\.dev/[^/]+/[^/]+$", lookup(var.urls_repositorios, "docker", "")))
    error_message = "urls_repositorios debe tener docker con la forma <región>-docker.pkg.dev/<proyecto>/<repo>."
  }
}

variable "prompt_log_retention_days" {
  description = "Días que se guarda el registro de peticiones y respuestas de los endpoints de cada sandbox"
  type        = number
  default     = 90

  validation {
    condition     = var.prompt_log_retention_days >= 1 && var.prompt_log_retention_days <= 3650 && floor(var.prompt_log_retention_days) == var.prompt_log_retention_days
    error_message = "prompt_log_retention_days debe ser un entero entre 1 y 3650."
  }
}

variable "lectores_registro" {
  description = "Miembros IAM de plataforma que leen el registro de peticiones de todos los sandboxes, como group:revisores-ia@empresa.com"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for m in var.lectores_registro : can(regex("^(user|group|serviceAccount):", m))])
    error_message = "Cada miembro de lectores_registro debe empezar con user:, group: o serviceAccount:."
  }
}

variable "cost_guard" {
  description = "Salida cost_guard de 4-ai-platform; los presupuestos publican en topico"
  type = object({
    topico = string
  })

  validation {
    condition     = can(regex("^projects/[^/]+/topics/[^/]+$", var.cost_guard.topico))
    error_message = "cost_guard.topico debe tener la forma projects/<p>/topics/<t>."
  }
}

variable "imagenes_agentes" {
  description = "Equipo => imagen de su agente en Artifact Registry; los equipos sin entrada usan imagen_agente_inicial"
  type        = map(string)
  default     = {}
}

variable "imagen_agente_inicial" {
  description = "Imagen con la que nace el servicio de agentes hasta que el equipo publica la suya; si es null, <urls_repositorios.docker>/agente-inicial:latest, que plataforma copia al repositorio compartido"
  type        = string
  default     = null
}

variable "servicios_aprobados_agentes" {
  description = "Equipo => IDs de los servicios de Cloud Run (APIs internas) que su agente puede invocar; vacío por defecto"
  type        = map(list(string))
  default     = {}
}

variable "adjuntos_psc_endpoints" {
  description = "Equipo => service attachment de su endpoint de Vertex AI (aparece al desplegar el primer modelo); crea la IP y la regla de PSC en la subred del equipo"
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for a in values(var.adjuntos_psc_endpoints) : can(regex("^projects/[^/]+/regions/[^/]+/serviceAttachments/[^/]+$", a))])
    error_message = "Cada valor de adjuntos_psc_endpoints debe tener la forma projects/<p>/regions/<r>/serviceAttachments/<nombre>."
  }
}

variable "adjuntos_psc_vector_search" {
  description = "Equipo => service attachment del index endpoint de Vector Search que creó el equipo; crea la IP y la regla de PSC en la subred del equipo"
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for a in values(var.adjuntos_psc_vector_search) : can(regex("^projects/[^/]+/regions/[^/]+/serviceAttachments/[^/]+$", a))])
    error_message = "Cada valor de adjuntos_psc_vector_search debe tener la forma projects/<p>/regions/<r>/serviceAttachments/<nombre>."
  }
}

variable "version_runtime_tpu" {
  description = "Versión de software de las TPU v5e de los sandboxes"
  type        = string
  default     = "v2-alpha-tpuv5-lite"
}

variable "cost_center" {
  description = "Centro de costos (etiqueta) de los sandboxes"
  type        = string
  default     = "ti-ia"
}
