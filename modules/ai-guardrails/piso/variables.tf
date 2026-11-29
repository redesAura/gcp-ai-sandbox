variable "padre" {
  description = "Dónde aplica el piso: folders/<id>, organizations/<id> o projects/<id>. Solo en un proyecto se conecta a Vertex AI (bloquea las llamadas que no pasan los filtros)"
  type        = string

  validation {
    condition     = can(regex("^(folders/[0-9]+|organizations/[0-9]+|projects/[a-z0-9-]+)$", var.padre))
    error_message = "padre debe ser folders/<id>, organizations/<id> o projects/<id>."
  }
}

variable "nivel_confianza" {
  description = "Nivel de confianza mínimo para bloquear"
  type        = string
  default     = "MEDIUM_AND_ABOVE"

  validation {
    condition     = contains(["LOW_AND_ABOVE", "MEDIUM_AND_ABOVE", "HIGH"], var.nivel_confianza)
    error_message = "nivel_confianza debe ser LOW_AND_ABOVE, MEDIUM_AND_ABOVE o HIGH."
  }
}
