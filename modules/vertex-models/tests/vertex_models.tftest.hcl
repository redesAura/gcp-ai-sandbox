mock_provider "google" {}

mock_provider "google-beta" {}

variables {
  padre              = "folders/123456789012"
  modelos_permitidos = ["gemini", "gemma", "llama"]
}

run "politica_en_la_carpeta" {
  command = plan

  assert {
    condition     = google_org_policy_policy.modelos_permitidos.name == "folders/123456789012/policies/vertexai.allowedModels"
    error_message = "La política debe ser vertexai.allowedModels sobre la carpeta."
  }

  assert {
    condition     = google_org_policy_policy.modelos_permitidos.parent == "folders/123456789012"
    error_message = "El padre de la política debe ser la carpeta."
  }
}

run "valores_salen_de_las_familias" {
  command = plan

  assert {
    condition     = contains(output.valores_permitidos, "publishers/google/models/gemini-2.5-flash:predict")
    error_message = "gemini debe habilitar Gemini 2.5 Flash."
  }

  assert {
    condition     = contains(output.valores_permitidos, "publishers/google/models/gemma3:deploy")
    error_message = "gemma debe habilitar el despliegue de Gemma 3."
  }

  assert {
    condition     = contains(output.valores_permitidos, "publishers/meta/models/llama3-3:deploy")
    error_message = "llama debe habilitar el despliegue de Llama 3.3."
  }

  assert {
    condition     = length([for v in output.valores_permitidos : v if startswith(v, "publishers/mistralai/")]) == 0
    error_message = "mistral no está en la lista, así que sus modelos no deben aparecer."
  }

  assert {
    condition     = contains(output.valores_permitidos, "publishers/google/models/text-embedding-005:predict")
    error_message = "Los embeddings de Vertex AI deben quedar permitidos por defecto."
  }

  assert {
    condition     = google_org_policy_policy.modelos_permitidos.spec[0].rules[0].values[0].allowed_values == output.valores_permitidos
    error_message = "La política debe permitir exactamente los valores calculados."
  }

  assert {
    condition     = alltrue([for v in output.valores_permitidos : can(regex("^publishers/[a-z0-9-]+/models/[a-z0-9._@-]+:(predict|deploy|tune)$", v))])
    error_message = "Todos los valores deben tener la forma publishers/<editor>/models/<modelo>:<acción>, sin comodines."
  }
}

run "valor_explicito_y_familia_adicional" {
  command = plan

  variables {
    modelos_permitidos   = ["gemini", "qwen", "publishers/google/models/gemma3:deploy"]
    familias_adicionales = { qwen = ["publishers/qwen/models/qwen3:deploy"] }
    incluir_embeddings   = false
  }

  assert {
    condition     = contains(output.valores_permitidos, "publishers/qwen/models/qwen3:deploy")
    error_message = "La familia adicional debe sumarse a la política."
  }

  assert {
    condition     = contains(output.valores_permitidos, "publishers/google/models/gemma3:deploy") && !contains(output.valores_permitidos, "publishers/google/models/gemma3:tune")
    error_message = "Un valor explícito habilita solo ese modelo y esa acción."
  }

  assert {
    condition     = !contains(output.valores_permitidos, "publishers/google/models/text-embedding-005:predict")
    error_message = "Sin incluir_embeddings no se agregan los modelos de embeddings."
  }
}

run "lista_vacia_falla" {
  command = plan

  variables {
    modelos_permitidos = []
  }

  expect_failures = [var.modelos_permitidos]
}

run "familia_desconocida_falla" {
  command = plan

  variables {
    modelos_permitidos = ["gemini", "deepseek"]
  }

  expect_failures = [var.modelos_permitidos]
}

run "comodin_falla" {
  command = plan

  variables {
    modelos_permitidos = ["publishers/google/models/gemini-*"]
  }

  expect_failures = [var.modelos_permitidos]
}

run "padre_invalido_falla" {
  command = plan

  variables {
    padre = "projects/redesaura-ai-platform"
  }

  expect_failures = [var.padre]
}
