variable "padre" {
  description = "Carpeta u organización donde se aplica la política, por ejemplo folders/123456789"
  type        = string

  validation {
    condition     = can(regex("^(folders|organizations)/[0-9]+$", var.padre))
    error_message = "padre debe tener la forma folders/<id> u organizations/<id>."
  }
}

variable "modelos_permitidos" {
  description = "Familias permitidas (llaves de familias, por ejemplo gemini, gemma, llama) o valores explícitos publishers/<editor>/models/<modelo>:<acción>"
  type        = list(string)

  validation {
    condition     = length(var.modelos_permitidos) > 0
    error_message = "modelos_permitidos no puede estar vacía: una política sin valores bloquearía todos los modelos."
  }

  validation {
    condition = alltrue([
      for m in var.modelos_permitidos :
      contains(keys(merge(var.familias, var.familias_adicionales)), m) || can(regex("^publishers/[a-z0-9-]+/models/[a-z0-9._@-]+:(predict|deploy|tune)$", m))
    ])
    error_message = "Cada elemento de modelos_permitidos debe ser una familia conocida o un valor publishers/<editor>/models/<modelo>:(predict|deploy|tune)."
  }
}

variable "familias" {
  description = "Familia => valores de Model Garden que habilita. La política no acepta comodines, así que cada modelo va con su ID y acción"
  type        = map(list(string))
  default = {
    gemini = [
      "publishers/google/models/gemini-2.5-pro:predict",
      "publishers/google/models/gemini-2.5-flash:predict",
      "publishers/google/models/gemini-2.5-flash:tune",
      "publishers/google/models/gemini-2.5-flash-lite:predict",
      "publishers/google/models/gemini-2.0-flash-001:predict",
      "publishers/google/models/gemini-2.0-flash-001:tune",
    ]
    gemma = [
      "publishers/google/models/gemma3:deploy",
      "publishers/google/models/gemma3:tune",
      "publishers/google/models/gemma2:deploy",
      "publishers/google/models/gemma2:tune",
    ]
    llama = [
      "publishers/meta/models/llama3-3:deploy",
      "publishers/meta/models/llama3-3:tune",
      "publishers/meta/models/llama3_1:deploy",
      "publishers/meta/models/llama3_1:tune",
      "publishers/meta/models/llama-3.3-70b-instruct-maas:predict",
    ]
    mistral = [
      "publishers/mistralai/models/mistral-small-2503:predict",
      "publishers/mistralai/models/codestral-2501:predict",
    ]
  }

  validation {
    condition = alltrue(flatten([
      for f, valores in var.familias : [for v in valores : can(regex("^publishers/[a-z0-9-]+/models/[a-z0-9._@-]+:(predict|deploy|tune)$", v))]
    ]))
    error_message = "Los valores de familias deben tener la forma publishers/<editor>/models/<modelo>:(predict|deploy|tune)."
  }
}

variable "familias_adicionales" {
  description = "Familias nuevas o que reemplazan a las de familias; agregar una requiere revisión de licencia y de seguridad"
  type        = map(list(string))
  default     = {}

  validation {
    condition = alltrue(flatten([
      for f, valores in var.familias_adicionales : concat(
        [can(regex("^[a-z][a-z0-9-]*$", f)), length(valores) > 0],
        [for v in valores : can(regex("^publishers/[a-z0-9-]+/models/[a-z0-9._@-]+:(predict|deploy|tune)$", v))]
      )
    ]))
    error_message = "Cada familia adicional necesita un nombre [a-z0-9-] y al menos un valor publishers/<editor>/models/<modelo>:(predict|deploy|tune)."
  }
}

variable "incluir_embeddings" {
  description = "Agrega los modelos de embeddings de Vertex AI, que Vector Search necesita para generar los vectores"
  type        = bool
  default     = true
}

variable "modelos_embeddings" {
  description = "Modelos de embeddings que se agregan cuando incluir_embeddings es true"
  type        = list(string)
  default = [
    "publishers/google/models/text-embedding-005:predict",
    "publishers/google/models/text-multilingual-embedding-002:predict",
    "publishers/google/models/gemini-embedding-001:predict",
  ]

  validation {
    condition     = alltrue([for v in var.modelos_embeddings : can(regex("^publishers/[a-z0-9-]+/models/[a-z0-9._@-]+:(predict|deploy|tune)$", v))])
    error_message = "Los modelos de embeddings deben tener la forma publishers/<editor>/models/<modelo>:(predict|deploy|tune)."
  }
}
