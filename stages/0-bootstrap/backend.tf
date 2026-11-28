# El primer apply de esta etapa es con estado local; después el estado se mueve aquí (ver README)
terraform {
  backend "gcs" {
    prefix = "0-bootstrap"
  }
}
