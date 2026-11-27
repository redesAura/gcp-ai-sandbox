locals {
  zonas = toset(["raw", "curated"])

  # El dueño de cada zona solo escribe ahí; quien escribe curated también lee raw
  lectores_bucket = {
    raw     = var.cuentas_dlp
    curated = var.lectores_curated
  }
  escritores_bucket = {
    raw     = { for m in var.escritores_raw : m => "roles/storage.objectCreator" }
    curated = { for m in var.cuentas_dlp : m => "roles/storage.objectUser" }
  }
  # Quien carga raw no puede leerlo: rol propio sin bigquery.tables.getData
  rol_carga_raw = "projects/${var.proyecto}/roles/${google_project_iam_custom_role.carga_raw.role_id}"
  escritores_dataset = {
    raw     = { for m in var.escritores_raw : m => local.rol_carga_raw }
    curated = { for m in var.cuentas_dlp : m => "roles/bigquery.dataEditor" }
  }

  permisos_bucket = merge(
    { for par in flatten([for zona, miembros in local.lectores_bucket : [for m in miembros : { zona = zona, miembro = m, rol = "roles/storage.objectViewer" }]]) : "${par.zona}/${par.rol}/${par.miembro}" => par },
    { for par in flatten([for zona, miembros in local.escritores_bucket : [for m, rol in miembros : { zona = zona, miembro = m, rol = rol }]]) : "${par.zona}/${par.rol}/${par.miembro}" => par },
  )

  permisos_dataset = merge(
    { for par in flatten([for zona, miembros in local.lectores_bucket : [for m in miembros : { zona = zona, miembro = m, rol = "roles/bigquery.dataViewer" }]]) : "${par.zona}/${par.rol}/${par.miembro}" => par },
    { for par in flatten([for zona, miembros in local.escritores_dataset : [for m, rol in miembros : { zona = zona, miembro = m, rol = rol }]]) : "${par.zona}/${par.rol}/${par.miembro}" => par },
  )
}

resource "google_storage_bucket" "zona" {
  #checkov:skip=CKV_GCP_62:el acceso a objetos queda en los logs de auditoría de acceso a datos que activa 1-org
  for_each = local.zonas

  name                        = "${var.nombre}-${each.key}"
  project                     = var.proyecto
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false
  labels                      = merge(var.etiquetas, { zona = each.key })

  encryption {
    default_kms_key_name = var.llave_storage
  }

  versioning {
    enabled = true
  }

  soft_delete_policy {
    retention_duration_seconds = 604800 # 7 días
  }

  lifecycle_rule {
    condition {
      days_since_noncurrent_time = var.dias_version_no_actual
    }
    action {
      type = "Delete"
    }
  }
}

resource "google_bigquery_dataset" "zona" {
  for_each = local.zonas

  dataset_id                 = "${replace(var.nombre, "-", "_")}_${each.key}"
  project                    = var.proyecto
  location                   = var.region
  description                = "Zona ${each.key} del lago de datos"
  max_time_travel_hours      = "168" # 7 días, el máximo
  delete_contents_on_destroy = false
  labels                     = merge(var.etiquetas, { zona = each.key })

  default_encryption_configuration {
    kms_key_name = var.llave_bigquery
  }
}

resource "google_project_iam_custom_role" "carga_raw" {
  project     = var.proyecto
  role_id     = "cargaDatosRaw"
  title       = "Carga de datos a raw"
  description = "Crea tablas y carga datos en el dataset raw sin poder leerlos"
  permissions = [
    "bigquery.tables.create",
    "bigquery.tables.get",
    "bigquery.tables.update",
    "bigquery.tables.updateData",
  ]
}

resource "google_project_iam_member" "trabajos_carga_raw" {
  for_each = toset(var.escritores_raw)

  project = var.proyecto
  role    = "roles/bigquery.jobUser"
  member  = each.value
}

resource "google_storage_bucket_iam_member" "zona" {
  for_each = local.permisos_bucket

  bucket = google_storage_bucket.zona[each.value.zona].name
  role   = each.value.rol
  member = each.value.miembro
}

resource "google_bigquery_dataset_iam_member" "zona" {
  for_each = local.permisos_dataset

  project    = var.proyecto
  dataset_id = google_bigquery_dataset.zona[each.value.zona].dataset_id
  role       = each.value.rol
  member     = each.value.miembro
}

resource "google_tags_location_tag_binding" "bucket" {
  for_each = var.sensibilidad

  parent    = "//storage.googleapis.com/projects/_/buckets/${google_storage_bucket.zona[each.key].name}"
  tag_value = each.value
  location  = var.region
}

resource "google_tags_location_tag_binding" "dataset" {
  for_each = var.sensibilidad

  parent    = "//bigquery.googleapis.com/projects/${var.proyecto}/datasets/${google_bigquery_dataset.zona[each.key].dataset_id}"
  tag_value = each.value
  location  = var.region
}
