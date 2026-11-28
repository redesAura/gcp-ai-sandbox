locals {
  familias = merge(var.familias, var.familias_adicionales)

  valores_explicitos = [for m in var.modelos_permitidos : m if !contains(keys(local.familias), m)]
  valores_familias   = flatten([for m in var.modelos_permitidos : lookup(local.familias, m, [])])
  valores_embeddings = var.incluir_embeddings ? var.modelos_embeddings : []

  valores_permitidos = sort(distinct(concat(local.valores_familias, local.valores_explicitos, local.valores_embeddings)))
}

resource "google_org_policy_policy" "modelos_permitidos" {
  name   = "${var.padre}/policies/vertexai.allowedModels"
  parent = var.padre

  spec {
    rules {
      values {
        allowed_values = local.valores_permitidos
      }
    }
  }

  lifecycle {
    precondition {
      condition     = length(local.valores_permitidos) <= 500
      error_message = "Una política de organización admite como máximo 500 valores."
    }
  }
}
