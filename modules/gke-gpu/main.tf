locals {
  roles_nodos = [
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/monitoring.viewer",
    "roles/stackdriver.resourceMetadata.writer",
    "roles/artifactregistry.reader",
  ]

  oauth_scopes = ["https://www.googleapis.com/auth/cloud-platform"]

  # Clúster zonal si hay zona; si no, regional
  ubicacion = coalesce(var.zona, var.region)
}

resource "google_service_account" "nodos" {
  project      = var.proyecto
  account_id   = "${var.nombre}-nodos"
  display_name = "Nodos de GKE ${var.nombre}"
}

resource "google_project_iam_member" "nodos" {
  for_each = toset(local.roles_nodos)

  project = var.proyecto
  role    = each.value
  member  = "serviceAccount:${google_service_account.nodos.email}"
}

resource "google_container_cluster" "cluster" {
  #checkov:skip=CKV_GCP_12:Dataplane V2 aplica las NetworkPolicy; el bloque network_policy no se usa con ADVANCED_DATAPATH
  #checkov:skip=CKV_GCP_65:Los grupos de Google para RBAC se configuran a nivel de organización
  #checkov:skip=CKV_GCP_66:Binary Authorization queda fuera del alcance del sandbox
  #checkov:skip=CKV_GCP_21:Las etiquetas llegan por variable y su validación exige las obligatorias
  name     = var.nombre
  project  = var.proyecto
  location = local.ubicacion

  network    = var.red
  subnetwork = var.subred

  remove_default_node_pool = true
  initial_node_count       = 1
  deletion_protection      = var.proteccion_borrado

  datapath_provider           = "ADVANCED_DATAPATH"
  enable_shielded_nodes       = true
  enable_intranode_visibility = true
  resource_labels             = var.etiquetas

  ip_allocation_policy {
    cluster_secondary_range_name  = var.rango_pods
    services_secondary_range_name = var.rango_services
  }

  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = true
    master_ipv4_cidr_block  = var.rango_control_plane

    # La región alterna también llega al endpoint privado
    master_global_access_config {
      enabled = true
    }
  }

  # Endpoint DNS del control plane: el acceso lo deciden IAM y VPC-SC, no la red de origen
  control_plane_endpoints_config {
    dns_endpoint_config {
      allow_external_traffic = true
    }
  }

  master_authorized_networks_config {
    dynamic "cidr_blocks" {
      for_each = var.redes_autorizadas
      content {
        display_name = cidr_blocks.key
        cidr_block   = cidr_blocks.value
      }
    }
  }

  workload_identity_config {
    workload_pool = "${var.proyecto}.svc.id.goog"
  }

  database_encryption {
    state    = "ENCRYPTED"
    key_name = var.llave_compute
  }

  release_channel {
    channel = var.canal_versiones
  }

  master_auth {
    client_certificate_config {
      issue_client_certificate = false
    }
  }

  node_config {
    service_account   = google_service_account.nodos.email
    oauth_scopes      = local.oauth_scopes
    boot_disk_kms_key = var.llave_compute

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }

  # Sin el pool por defecto, GKE refleja en el node_config del clúster el de uno de los pools (por
  # ejemplo spot = true del pool de GPU) y Terraform querría recrear el clúster en cada plan
  lifecycle {
    ignore_changes = [node_config]
  }
}

resource "google_container_node_pool" "sistema" {
  name     = "sistema"
  project  = var.proyecto
  location = local.ubicacion
  cluster  = google_container_cluster.cluster.name

  initial_node_count = 1

  autoscaling {
    total_min_node_count = 1
    total_max_node_count = var.pool_sistema.max
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type      = var.pool_sistema.machine_type
    image_type        = "COS_CONTAINERD"
    service_account   = google_service_account.nodos.email
    oauth_scopes      = local.oauth_scopes
    boot_disk_kms_key = var.llave_compute
    labels            = var.etiquetas
    resource_labels   = var.etiquetas

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }
}

resource "google_container_node_pool" "gpu" {
  for_each = var.gpu_node_pools

  name           = each.key
  project        = var.proyecto
  location       = local.ubicacion
  cluster        = google_container_cluster.cluster.name
  node_locations = each.value.zonas

  initial_node_count = each.value.min

  # Límites totales del pool, no por zona; ANY busca capacidad Spot en cualquier zona
  autoscaling {
    total_min_node_count = each.value.min
    total_max_node_count = each.value.max
    location_policy      = "ANY"
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type      = each.value.machine_type
    image_type        = "COS_CONTAINERD"
    spot              = each.value.spot
    service_account   = google_service_account.nodos.email
    oauth_scopes      = local.oauth_scopes
    boot_disk_kms_key = var.llave_compute
    labels            = var.etiquetas
    resource_labels   = var.etiquetas

    dynamic "guest_accelerator" {
      for_each = each.value.accelerator_type == null ? [] : [each.value]
      content {
        type  = guest_accelerator.value.accelerator_type
        count = guest_accelerator.value.accelerator_count

        gpu_driver_installation_config {
          gpu_driver_version = "LATEST"
        }
      }
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }
}
