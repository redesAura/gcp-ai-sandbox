terraform {
  required_version = ">= 1.9.0, < 2.0.0"
  required_providers {
    google      = { source = "hashicorp/google", version = "~> 6.0" }
    google-beta = { source = "hashicorp/google-beta", version = "~> 6.0" }
    archive     = { source = "hashicorp/archive", version = "~> 2.7" }
  }
}
