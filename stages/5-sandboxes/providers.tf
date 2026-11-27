# Billing Budgets y las llamadas sin proyecto propio se cobran a proyecto_cuota
provider "google" {
  region                = var.region
  user_project_override = true
  billing_project       = var.proyecto_cuota
}

provider "google-beta" {
  region                = var.region
  user_project_override = true
  billing_project       = var.proyecto_cuota
}
