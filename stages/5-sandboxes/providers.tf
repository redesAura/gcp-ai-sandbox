provider "google" {
  region = var.region
}

provider "google-beta" {
  region = var.region
}

# Billing Budgets no tiene proyecto propio: sus llamadas se cobran a proyecto_cuota. El resto de
# las llamadas usa el proyecto de la cuenta que aplica
provider "google" {
  alias                 = "cuota"
  region                = var.region
  user_project_override = true
  billing_project       = var.proyecto_cuota
}
