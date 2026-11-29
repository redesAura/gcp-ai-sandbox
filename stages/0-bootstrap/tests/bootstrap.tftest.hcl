mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      name  = "projects/redesaura-seed/serviceAccounts/sa-mock@redesaura-seed.iam.gserviceaccount.com"
      email = "sa-mock@redesaura-seed.iam.gserviceaccount.com"
    }
  }
}
mock_provider "google-beta" {}

variables {
  org_id          = "123456789012"
  billing_account = "ABCDEF-123456-ABCDEF"
  prefijo_empresa = "redesaura"
  github_org      = "redesAura"
  github_repo     = "gcp-ai-sandbox"
}

run "bucket_tiene_versionado" {
  command = plan

  assert {
    condition     = google_storage_bucket.estado.versioning[0].enabled == true
    error_message = "El bucket de estado debe tener versionado."
  }
}

run "bucket_sin_acceso_publico" {
  command = plan

  assert {
    condition     = google_storage_bucket.estado.public_access_prevention == "enforced"
    error_message = "El bucket de estado no debe ser público."
  }

  assert {
    condition     = google_storage_bucket.estado.uniform_bucket_level_access == true
    error_message = "El bucket debe usar acceso uniforme."
  }
}

run "una_sa_por_etapa" {
  command = plan

  assert {
    condition     = length(google_service_account.etapa) == 5
    error_message = "Debe existir una cuenta de servicio por cada una de las 5 etapas."
  }
}

run "wif_solo_este_repo" {
  command = plan

  assert {
    condition     = google_iam_workload_identity_pool_provider.github.attribute_condition == "assertion.repository == \"redesAura/gcp-ai-sandbox\""
    error_message = "El proveedor de WIF solo debe aceptar este repositorio."
  }
}

run "org_id_invalido_falla" {
  command = plan

  variables {
    org_id = "abc123"
  }

  expect_failures = [var.org_id]
}

run "bucket_usa_cmek" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = google_storage_bucket.estado.encryption[0].default_kms_key_name == google_kms_crypto_key.estado.id
    error_message = "El bucket debe cifrarse con la llave de KMS."
  }
}

run "cuentas_solo_desde_su_environment" {
  command = plan

  assert {
    condition     = alltrue([for etapa, m in google_service_account_iam_member.wif : endswith(m.member, "/attribute.env_ref/${etapa}@refs/heads/main")])
    error_message = "La cuenta que aplica una etapa solo debe poder usarse desde el environment de esa etapa y desde main."
  }

  assert {
    condition     = alltrue([for k, m in google_service_account_iam_member.wif_plan : endswith(k, "/plan") ? endswith(m.member, "/attribute.environment/plan") : endswith(m.member, "/attribute.env_ref/drift@refs/heads/main")])
    error_message = "Las cuentas de plan solo deben poder usarse desde los environments plan y drift."
  }

  assert {
    condition     = google_iam_workload_identity_pool_provider.github.attribute_mapping["attribute.environment"] == "assertion.environment"
    error_message = "El proveedor de WIF debe exponer el environment del job."
  }
}

run "cuentas_de_plan_solo_lectura" {
  command = plan

  assert {
    condition     = length(google_service_account.plan) == 5
    error_message = "Debe existir una cuenta de plan por etapa."
  }

  assert {
    condition     = alltrue([for m in google_organization_iam_member.plan : contains(["roles/viewer", "roles/iam.securityReviewer", "roles/orgpolicy.policyViewer", "roles/accesscontextmanager.policyReader", "roles/resourcemanager.folderViewer", "roles/resourcemanager.tagViewer", "roles/essentialcontacts.viewer", "roles/securitycenter.notificationConfigViewer", "roles/logging.viewer", "roles/modelarmor.floorSettingsViewer"], m.role)])
    error_message = "Las cuentas de plan solo deben tener roles de lectura."
  }

  assert {
    condition     = alltrue([for m in google_storage_bucket_iam_member.estado_plan : m.role == "roles/storage.objectViewer"])
    error_message = "Las cuentas de plan no deben poder escribir el estado."
  }
}

run "roles_de_5_sandboxes_en_la_organizacion" {
  command = plan

  assert {
    condition     = toset([for k, m in google_organization_iam_member.etapa : m.role if startswith(k, "5-sandboxes/")]) == toset(["roles/compute.xpnAdmin", "roles/billing.user", "roles/billing.costsManager", "roles/accesscontextmanager.policyEditor"])
    error_message = "sa-5-sandboxes solo debe tener sus 4 roles de organización; crear y borrar proyectos lo da 1-org en la carpeta equipos."
  }
}

run "sandboxes_usa_la_semilla_como_proyecto_de_cuota" {
  command = plan

  assert {
    condition     = contains(keys(google_project_service.apis), "billingbudgets.googleapis.com") && contains(keys(google_project_service.apis), "cloudquotas.googleapis.com")
    error_message = "La semilla debe tener habilitadas las APIs de presupuestos y cuotas."
  }

  assert {
    condition     = toset(keys(google_project_iam_member.consumo_semilla)) == toset(["5-sandboxes", "plan-5-sandboxes"]) && alltrue([for m in google_project_iam_member.consumo_semilla : m.role == "roles/serviceusage.serviceUsageConsumer" && m.project == "redesaura-seed"])
    error_message = "La cuenta de apply y la de plan de 5-sandboxes deben poder usar la semilla como proyecto de cuota."
  }
}

run "facturacion_fuera_de_la_organizacion" {
  command = plan

  variables {
    facturacion_en_organizacion = false
  }

  assert {
    condition     = length([for k, m in google_organization_iam_member.etapa : k if startswith(m.role, "roles/billing.")]) == 0
    error_message = "Con la cuenta fuera de la organización no debe quedar ningún rol de Billing en la organización."
  }

  assert {
    condition     = toset(keys(google_billing_account_iam_member.etapa)) == toset(["1-org/roles/billing.user", "4-ai-platform/roles/billing.user", "5-sandboxes/roles/billing.user", "5-sandboxes/roles/billing.costsManager"])
    error_message = "Los roles de Billing de las etapas deben darse sobre la cuenta de facturación."
  }

  assert {
    condition     = toset(keys(google_billing_account_iam_member.plan)) == toset(["4-ai-platform", "5-sandboxes"]) && length(google_organization_iam_member.plan_facturacion) == 0
    error_message = "Las cuentas de plan de 4-ai-platform y 5-sandboxes deben leer la facturación sobre la cuenta."
  }
}
