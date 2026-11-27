resource "google_iam_workload_identity_pool" "github" {
  project                   = google_project.seed.project_id
  workload_identity_pool_id = "github-pool"
  display_name              = "GitHub Actions"
}

resource "google_iam_workload_identity_pool_provider" "github" {
  #checkov:skip=CKV_GCP_125:attribute_condition restricts by assertion.repository to this repo only; checkov only recognises assertion.sub
  project                            = google_project.seed.project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-provider"
  display_name                       = "GitHub OIDC"

  attribute_mapping = {
    "google.subject"        = "assertion.sub"
    "attribute.repository"  = "assertion.repository"
    "attribute.environment" = "assertion.environment"
  }

  attribute_condition = "assertion.repository == \"${var.github_org}/${var.github_repo}\""

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

# Cada cuenta solo se puede usar desde un job que corre en un environment de GitHub. Las reglas
# de los environments (aprobadores, solo main) las aplica GitHub aunque un PR edite los workflows:
#   <etapa>  apply de esa etapa, solo desde main y con aprobación
#   plan     plan de un PR, con aprobación de un mantenedor antes de recibir credenciales
#   drift    detección de drift diaria, solo desde main
resource "google_service_account_iam_member" "wif" {
  for_each = google_service_account.etapa

  service_account_id = each.value.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.environment/${each.key}"
}

resource "google_service_account_iam_member" "wif_plan" {
  for_each = { for par in setproduct(keys(google_service_account.plan), ["plan", "drift"]) : "${par[0]}/${par[1]}" => { etapa = par[0], environment = par[1] } }

  service_account_id = google_service_account.plan[each.value.etapa].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.environment/${each.value.environment}"
}
