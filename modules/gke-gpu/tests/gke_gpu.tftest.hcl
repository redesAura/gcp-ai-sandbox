mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      email = "redesaura-gpu-nodos@redesaura-ai-platform.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google-beta" {}

variables {
  proyecto            = "redesaura-ai-platform"
  nombre              = "redesaura-gpu"
  region              = "us-central1"
  red                 = "https://www.googleapis.com/compute/v1/projects/redesaura-net-hub/global/networks/vpc-spoke"
  subred              = "https://www.googleapis.com/compute/v1/projects/redesaura-net-hub/regions/us-central1/subnetworks/snet-ai-platform-usc1"
  rango_pods          = "gke-pods-usc1"
  rango_services      = "gke-services-usc1"
  rango_control_plane = "10.10.40.0/28"
  redes_autorizadas   = { ai-platform = "10.10.0.0/16" }
  llave_compute       = "projects/redesaura-security/locations/us-central1/keyRings/redesaura-cmek/cryptoKeys/compute"
  proteccion_borrado  = false

  etiquetas = {
    team        = "plataforma"
    owner       = "plataforma"
    cost_center = "cc-ia"
    expires     = "never"
    managed_by  = "terraform"
  }
}

run "cluster_privado" {
  command = plan

  assert {
    condition     = google_container_cluster.cluster.private_cluster_config[0].enable_private_nodes && google_container_cluster.cluster.private_cluster_config[0].enable_private_endpoint
    error_message = "El clúster debe tener nodos y endpoint privados."
  }

  assert {
    condition     = google_container_cluster.cluster.private_cluster_config[0].master_ipv4_cidr_block == "10.10.40.0/28"
    error_message = "El control plane debe usar el /28 reservado."
  }

  assert {
    condition     = google_container_cluster.cluster.remove_default_node_pool
    error_message = "El node pool por defecto debe eliminarse."
  }

  assert {
    condition     = google_container_cluster.cluster.ip_allocation_policy[0].cluster_secondary_range_name == "gke-pods-usc1"
    error_message = "El clúster debe ser VPC-native con el rango de pods de la subred."
  }

  assert {
    condition     = google_container_cluster.cluster.workload_identity_config[0].workload_pool == "redesaura-ai-platform.svc.id.goog"
    error_message = "Workload Identity debe estar activo."
  }
}

run "cmek_en_etcd_y_discos" {
  command = plan

  assert {
    condition     = google_container_cluster.cluster.database_encryption[0].state == "ENCRYPTED" && google_container_cluster.cluster.database_encryption[0].key_name == var.llave_compute
    error_message = "Los secretos de etcd deben cifrarse con la llave de compute."
  }

  assert {
    condition     = google_container_node_pool.sistema.node_config[0].boot_disk_kms_key == var.llave_compute
    error_message = "El disco de arranque del pool de sistema debe usar CMEK."
  }

  assert {
    condition     = alltrue([for p in google_container_node_pool.gpu : p.node_config[0].boot_disk_kms_key == var.llave_compute])
    error_message = "Los discos de arranque de los pools de GPU deben usar CMEK."
  }
}

run "pools_gpu_escalan_a_cero_con_spot" {
  command = plan

  assert {
    condition     = toset(keys(google_container_node_pool.gpu)) == toset(["l4", "a100"])
    error_message = "Por defecto deben existir los pools l4 y a100."
  }

  assert {
    condition     = alltrue([for p in google_container_node_pool.gpu : p.autoscaling[0].total_min_node_count == 0])
    error_message = "Los pools de GPU deben escalar a cero."
  }

  assert {
    condition     = alltrue([for p in google_container_node_pool.gpu : p.node_config[0].spot])
    error_message = "Los pools de GPU deben ser Spot por defecto."
  }

  assert {
    condition     = google_container_node_pool.gpu["l4"].node_config[0].guest_accelerator[0].type == "nvidia-l4" && google_container_node_pool.gpu["l4"].autoscaling[0].total_max_node_count == 8
    error_message = "El pool l4 debe tener GPU nvidia-l4 y máximo 8 nodos."
  }

  assert {
    condition     = google_container_node_pool.gpu["l4"].node_config[0].guest_accelerator[0].gpu_driver_installation_config[0].gpu_driver_version == "LATEST"
    error_message = "Los drivers de GPU deben instalarse automáticamente."
  }
}

run "sin_taint_manual_de_gpu" {
  command = plan

  # GKE pone el taint nvidia.com/gpu en los pools con acelerador
  assert {
    condition     = alltrue([for p in google_container_node_pool.gpu : length(p.node_config[0].taint) == 0])
    error_message = "Los pools no deben llevar un taint manual de GPU; GKE lo agrega solo a los pools con acelerador."
  }
}

run "control_plane_alcanzable" {
  command = plan

  assert {
    condition     = google_container_cluster.cluster.control_plane_endpoints_config[0].dns_endpoint_config[0].allow_external_traffic
    error_message = "El endpoint DNS del control plane debe estar activo para usar kubectl con IAM."
  }

  assert {
    condition     = google_container_cluster.cluster.private_cluster_config[0].master_global_access_config[0].enabled
    error_message = "El endpoint privado debe aceptar tráfico de la región alterna."
  }
}

run "etiquetas_en_cluster_y_nodos" {
  command = plan

  assert {
    condition     = google_container_cluster.cluster.resource_labels["team"] == "plataforma"
    error_message = "El clúster debe llevar las etiquetas."
  }

  assert {
    condition     = alltrue([for p in google_container_node_pool.gpu : p.node_config[0].resource_labels["cost_center"] == "cc-ia"])
    error_message = "Los nodos deben llevar las etiquetas."
  }
}

run "cuenta_de_nodos_con_roles_minimos" {
  command = plan

  assert {
    condition     = length(google_project_iam_member.nodos) == 5
    error_message = "La cuenta de los nodos solo recibe los cinco roles mínimos."
  }

  assert {
    condition     = !contains([for m in google_project_iam_member.nodos : m.role], "roles/editor")
    error_message = "La cuenta de los nodos no puede tener Editor."
  }
}

run "pool_h100_por_variable" {
  command = plan

  variables {
    gpu_node_pools = {
      h100 = {
        machine_type      = "a3-highgpu-8g"
        accelerator_type  = "nvidia-h100-80gb"
        accelerator_count = 8
        min               = 0
        max               = 1
        spot              = false
        zonas             = ["us-central1-a"]
      }
    }
  }

  assert {
    condition     = !google_container_node_pool.gpu["h100"].node_config[0].spot
    error_message = "spot = false debe respetarse."
  }

  assert {
    condition     = google_container_node_pool.gpu["h100"].node_config[0].guest_accelerator[0].count == 8
    error_message = "accelerator_count debe respetarse."
  }
}

run "max_menor_que_min_falla" {
  command = plan

  variables {
    gpu_node_pools = {
      l4 = { machine_type = "g2-standard-8", accelerator_type = "nvidia-l4", min = 3, max = 2 }
    }
  }

  expect_failures = [var.gpu_node_pools]
}

run "control_plane_que_no_es_28_falla" {
  command = plan

  variables {
    rango_control_plane = "10.10.40.0/24"
  }

  expect_failures = [var.rango_control_plane]
}

run "etiquetas_incompletas_fallan" {
  command = plan

  variables {
    etiquetas = { team = "plataforma" }
  }

  expect_failures = [var.etiquetas]
}

run "salidas" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = output.cuenta_nodos == "redesaura-gpu-nodos@redesaura-ai-platform.iam.gserviceaccount.com"
    error_message = "La salida debe exponer la cuenta de los nodos."
  }
}

run "cluster_zonal_con_pool_de_sistema_chico" {
  command = plan

  variables {
    zona         = "us-central1-a"
    pool_sistema = { machine_type = "e2-standard-2", max = 1 }
  }

  assert {
    condition     = google_container_cluster.cluster.location == "us-central1-a" && google_container_node_pool.sistema.location == "us-central1-a"
    error_message = "Con zona, el clúster y sus pools deben ser zonales."
  }

  assert {
    condition     = google_container_node_pool.sistema.node_config[0].machine_type == "e2-standard-2" && google_container_node_pool.sistema.autoscaling[0].total_max_node_count == 1
    error_message = "El pool de sistema debe tomar el tipo de máquina y el máximo de pool_sistema."
  }
}

run "zona_de_otra_region_falla" {
  command = plan

  variables {
    zona = "us-east4-a"
  }

  expect_failures = [var.zona]
}
