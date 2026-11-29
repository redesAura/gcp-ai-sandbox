locals {
  roles_por_etapa = {
    "1-org" = [
      "roles/resourcemanager.folderAdmin",
      "roles/orgpolicy.policyAdmin",
      "roles/logging.configWriter",
      "roles/resourcemanager.projectCreator",
      "roles/billing.user",
      "roles/iam.securityAdmin",
      "roles/securitycenter.notificationConfigEditor",
      "roles/essentialcontacts.admin",
      "roles/resourcemanager.tagAdmin",
      "roles/resourcemanager.tagUser",
      # Rol personalizado de apagado de cost-guard
      "roles/iam.organizationRoleAdmin",
    ]
    # Los roles que solo hacen falta en un proyecto de common los da 1-org sobre ese proyecto
    "2-security" = [
      "roles/accesscontextmanager.policyAdmin",
      "roles/compute.orgFirewallPolicyAdmin",
      "roles/compute.orgSecurityResourceAdmin",
    ]
    "3-networks"    = ["roles/compute.xpnAdmin"]
    "4-ai-platform" = ["roles/compute.xpnAdmin", "roles/billing.user"]
    # projectCreator y projectDeleter los da 1-org sobre la carpeta ai-sandbox/equipos
    "5-sandboxes" = [
      "roles/compute.xpnAdmin",
      "roles/billing.user",
      "roles/billing.costsManager",
      "roles/accesscontextmanager.policyEditor",
    ]
  }

  asignaciones = flatten([
    for etapa, roles in local.roles_por_etapa : [
      for rol in roles : { etapa = etapa, rol = rol }
    ]
  ])

  # Un rol de Billing dado en la organización solo alcanza a las cuentas de facturación que son de
  # esa organización; si la cuenta está fuera, el rol se da sobre la cuenta
  asignaciones_org         = [for a in local.asignaciones : a if var.facturacion_en_organizacion || !startswith(a.rol, "roles/billing.")]
  asignaciones_facturacion = [for a in local.asignaciones : a if !var.facturacion_en_organizacion && startswith(a.rol, "roles/billing.")]
}

resource "google_service_account" "etapa" {
  for_each = toset(var.etapas)

  project      = google_project.seed.project_id
  account_id   = "sa-${each.value}"
  display_name = "Terraform etapa ${each.value}"
}

resource "google_storage_bucket_iam_member" "estado" {
  for_each = google_service_account.etapa

  bucket = google_storage_bucket.estado.name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${each.value.email}"

  condition {
    title      = "solo-prefijo-${each.key}"
    expression = "resource.name == \"projects/_/buckets/${google_storage_bucket.estado.name}\" || resource.name.startsWith(\"projects/_/buckets/${google_storage_bucket.estado.name}/objects/${each.key}/\")"
  }
}

resource "google_organization_iam_member" "etapa" {
  for_each = { for a in local.asignaciones_org : "${a.etapa}/${a.rol}" => a }

  org_id = var.org_id
  role   = each.value.rol
  member = "serviceAccount:${google_service_account.etapa[each.value.etapa].email}"
}

resource "google_billing_account_iam_member" "etapa" {
  for_each = { for a in local.asignaciones_facturacion : "${a.etapa}/${a.rol}" => a }

  billing_account_id = var.billing_account
  role               = each.value.rol
  member             = "serviceAccount:${google_service_account.etapa[each.value.etapa].email}"
}

# Cuentas de solo lectura para el plan de los pull requests: el código de un PR no ha pasado
# revisión, así que nunca corre con la cuenta que aplica cambios
locals {
  # roles/viewer no cubre los recursos de organización y carpeta (el primer plan de 1-org en el
  # pipeline falló con resourcemanager.folders.get), así que se suman sus roles de solo lectura
  roles_plan = [
    "roles/viewer",
    "roles/iam.securityReviewer",
    "roles/orgpolicy.policyViewer",
    "roles/accesscontextmanager.policyReader",
    "roles/resourcemanager.folderViewer",
    "roles/resourcemanager.tagViewer",
    "roles/essentialcontacts.viewer",
    "roles/securitycenter.notificationConfigViewer",
    "roles/logging.viewer",
    "roles/modelarmor.floorSettingsViewer",
  ]

  asignaciones_plan = flatten([
    for etapa in var.etapas : [
      for rol in local.roles_plan : { etapa = etapa, rol = rol }
    ]
  ])
}

resource "google_service_account" "plan" {
  for_each = toset(var.etapas)

  project      = google_project.seed.project_id
  account_id   = "sa-plan-${each.value}"
  display_name = "Terraform plan (solo lectura) etapa ${each.value}"
}

resource "google_organization_iam_member" "plan" {
  for_each = { for a in local.asignaciones_plan : "${a.etapa}/${a.rol}" => a }

  org_id = var.org_id
  role   = each.value.rol
  member = "serviceAccount:${google_service_account.plan[each.value.etapa].email}"
}

# El plan de las etapas que manejan presupuestos tiene que leerlos (billing.budgets.get)
locals {
  etapas_plan_facturacion = toset([for e in ["4-ai-platform", "5-sandboxes"] : e if contains(var.etapas, e)])
}

resource "google_organization_iam_member" "plan_facturacion" {
  for_each = var.facturacion_en_organizacion ? local.etapas_plan_facturacion : toset([])

  org_id = var.org_id
  role   = "roles/billing.viewer"
  member = "serviceAccount:${google_service_account.plan[each.value].email}"
}

resource "google_billing_account_iam_member" "plan" {
  for_each = var.facturacion_en_organizacion ? toset([]) : local.etapas_plan_facturacion

  billing_account_id = var.billing_account
  role               = "roles/billing.viewer"
  member             = "serviceAccount:${google_service_account.plan[each.value].email}"
}

# Lee el estado de su etapa sin poder escribirlo; el plan de un PR corre con -lock=false
resource "google_storage_bucket_iam_member" "estado_plan" {
  for_each = google_service_account.plan

  bucket = google_storage_bucket.estado.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${each.value.email}"

  condition {
    title      = "solo-prefijo-${each.key}"
    expression = "resource.name == \"projects/_/buckets/${google_storage_bucket.estado.name}\" || resource.name.startsWith(\"projects/_/buckets/${google_storage_bucket.estado.name}/objects/${each.key}/\")"
  }
}

# 5-sandboxes usa la semilla como proyecto de cuota para las APIs de presupuestos y cuotas; el
# plan también las lee
resource "google_project_iam_member" "consumo_semilla" {
  for_each = {
    "5-sandboxes"      = google_service_account.etapa["5-sandboxes"].email
    "plan-5-sandboxes" = google_service_account.plan["5-sandboxes"].email
  }

  project = google_project.seed.project_id
  role    = "roles/serviceusage.serviceUsageConsumer"
  member  = "serviceAccount:${each.value}"
}
