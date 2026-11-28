mock_provider "google" {
  mock_resource "google_folder" {
    defaults = {
      name = "folders/111111111111"
    }
  }

  mock_resource "google_logging_organization_sink" {
    defaults = {
      writer_identity = "serviceAccount:o123456789012-000000@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }
}
mock_provider "google-beta" {}

override_resource {
  target = google_folder.equipos
  values = { name = "folders/999999999999" }
}

variables {
  org_id          = "123456789012"
  billing_account = "ABCDEF-123456-ABCDEF"
  prefijo_empresa = "redesaura"
  dominio         = "empresa.com"
  grupos = {
    plataforma  = "gcp-plataforma@empresa.com"
    seguridad   = "gcp-seguridad@empresa.com"
    auditoria   = "gcp-auditoria@empresa.com"
    facturacion = "gcp-facturacion@empresa.com"
  }
}

run "carpetas_bajo_la_organizacion" {
  command = plan

  assert {
    condition     = google_folder.common.parent == "organizations/123456789012" && google_folder.ai_sandbox.parent == "organizations/123456789012"
    error_message = "Las carpetas common y ai-sandbox deben colgar directo de la organización."
  }

  assert {
    condition     = google_folder.ai_sandbox.display_name == "ai-sandbox"
    error_message = "La carpeta de sandboxes debe llamarse ai-sandbox."
  }
}

run "carpeta_equipos_dentro_de_ai_sandbox" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = google_folder.equipos.parent == google_folder.ai_sandbox.name && google_folder.equipos.display_name == "equipos"
    error_message = "La carpeta equipos debe colgar de ai-sandbox para heredar sus políticas."
  }

  assert {
    condition     = output.carpetas.equipos == google_folder.equipos.name && toset(keys(output.carpetas)) == toset(["common", "ai_sandbox", "equipos"])
    error_message = "carpetas debe exponer common, ai_sandbox y equipos."
  }
}

run "proyectos_de_common" {
  command = plan

  assert {
    condition     = toset(keys(google_project.common)) == toset(["net-hub", "logging", "security"])
    error_message = "common debe tener los proyectos net-hub, logging y security."
  }

  assert {
    condition     = google_project.common["net-hub"].project_id == "redesaura-net-hub"
    error_message = "Los proyectos deben usar el prefijo de la empresa."
  }

  assert {
    condition     = alltrue([for p in google_project.common : p.auto_create_network == false])
    error_message = "Ningún proyecto debe crear la red default."
  }

  assert {
    condition = alltrue([
      for p in google_project.common : alltrue([
        for k in ["team", "owner", "cost_center", "expires", "managed_by"] : contains(keys(p.labels), k)
      ])
    ])
    error_message = "Los proyectos deben llevar las etiquetas obligatorias."
  }
}

run "sin_llaves_de_cuentas_de_servicio" {
  command = plan

  assert {
    condition     = google_org_policy_policy.booleana["iam.disableServiceAccountKeyCreation"].spec[0].rules[0].enforce == "TRUE"
    error_message = "La creación de llaves de cuentas de servicio debe estar bloqueada."
  }

  assert {
    condition     = google_org_policy_policy.booleana["iam.disableServiceAccountKeyUpload"].spec[0].rules[0].enforce == "TRUE"
    error_message = "La carga de llaves de cuentas de servicio debe estar bloqueada."
  }
}

run "solo_regiones_permitidas" {
  command = plan

  assert {
    condition     = toset(google_org_policy_policy.regiones_permitidas.spec[0].rules[0].values[0].allowed_values) == toset(["in:us-central1-locations", "in:us-east4-locations"])
    error_message = "Solo deben permitirse us-central1 y us-east4."
  }
}

run "sin_ip_publicas" {
  command = plan

  assert {
    condition     = google_org_policy_policy.sin_ip_publica_vm.spec[0].rules[0].deny_all == "TRUE"
    error_message = "Las VM no deben tener IP pública."
  }

  assert {
    condition     = google_org_policy_policy.booleana["sql.restrictPublicIp"].spec[0].rules[0].enforce == "TRUE"
    error_message = "Cloud SQL no debe tener IP pública."
  }
}

run "sandbox_aislado_y_con_cmek" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition     = google_org_policy_policy.sandbox_cmek_obligatorio.parent == google_folder.ai_sandbox.name
    error_message = "La política de CMEK debe aplicarse a la carpeta ai-sandbox."
  }

  assert {
    condition     = contains(google_org_policy_policy.sandbox_cmek_obligatorio.spec[0].rules[0].values[0].denied_values, "aiplatform.googleapis.com")
    error_message = "Vertex AI debe requerir CMEK en ai-sandbox."
  }

  assert {
    condition     = google_org_policy_policy.sandbox_llaves_de_security.spec[0].rules[0].values[0].allowed_values == tolist(["under:projects/redesaura-security"])
    error_message = "Las llaves CMEK solo pueden venir del proyecto security."
  }

  assert {
    condition     = google_org_policy_policy.sandbox_vpc_compartida.spec[0].rules[0].values[0].allowed_values == tolist(["under:${google_folder.common.name}", "under:${google_folder.ai_sandbox.name}"])
    error_message = "Los sandboxes solo pueden usar Shared VPC de common o ai-sandbox."
  }
}

run "cmek_cubre_buckets_discos_bigquery_y_vertex" {
  command = plan

  assert {
    condition     = alltrue([for s in ["storage.googleapis.com", "bigquery.googleapis.com", "compute.googleapis.com", "aiplatform.googleapis.com", "secretmanager.googleapis.com", "pubsub.googleapis.com", "dataflow.googleapis.com"] : contains(google_org_policy_policy.sandbox_cmek_obligatorio.spec[0].rules[0].values[0].denied_values, s)])
    error_message = "La política debe exigir CMEK en todos los servicios para los que 2-security crea llave."
  }
}

run "cmek_sin_storage_falla" {
  command = plan

  variables {
    servicios_cmek_obligatorio = ["bigquery.googleapis.com", "compute.googleapis.com", "aiplatform.googleapis.com"]
  }

  expect_failures = [var.servicios_cmek_obligatorio]
}

run "salidas_para_2_security" {
  command = plan

  assert {
    condition     = toset(keys(output.numeros_de_proyecto)) == toset(["net-hub", "logging", "security"]) && output.proyectos["security"] == "redesaura-security"
    error_message = "1-org debe publicar el id y el número de los proyectos de common."
  }
}

run "logs_de_auditoria_centralizados" {
  command = apply

  assert {
    condition     = google_logging_organization_sink.auditoria.include_children == true
    error_message = "El sink debe incluir todos los proyectos de la organización."
  }

  assert {
    condition     = google_logging_organization_sink.auditoria.destination == "logging.googleapis.com/${google_logging_project_bucket_config.auditoria.id}"
    error_message = "El sink debe escribir en el bucket de logs del proyecto logging."
  }

  assert {
    condition     = google_project_iam_member.sink_escribe_logs.member == google_logging_organization_sink.auditoria.writer_identity
    error_message = "La identidad del sink debe poder escribir en el bucket."
  }

  assert {
    condition     = google_logging_project_bucket_config.auditoria.project == "redesaura-logging"
    error_message = "Los logs deben guardarse en el proyecto logging."
  }
}

run "contactos_esenciales" {
  command = plan

  assert {
    condition     = contains(google_essential_contacts_contact.org["gcp-seguridad@empresa.com"].notification_category_subscriptions, "SECURITY")
    error_message = "El grupo de seguridad debe recibir las notificaciones de seguridad."
  }

  assert {
    condition     = google_org_policy_policy.contactos_del_dominio.spec[0].rules[0].values[0].allowed_values == tolist(["@empresa.com"])
    error_message = "Los contactos solo pueden ser del dominio de la empresa."
  }
}

run "restriccion_de_dominio_opcional" {
  command = plan

  assert {
    condition     = length(google_org_policy_policy.dominios_iam) == 0
    error_message = "Sin IDs de cliente no debe crearse la restricción de dominio."
  }
}

run "restriccion_de_dominio_activa" {
  command = plan

  variables {
    ids_cliente_permitidos = ["C0abc1234"]
  }

  assert {
    condition     = google_org_policy_policy.dominios_iam[0].spec[0].rules[0].values[0].allowed_values == tolist(["C0abc1234"])
    error_message = "La restricción de dominio debe usar los IDs de cliente."
  }
}

run "scc_desactivable" {
  command = plan

  variables {
    habilitar_scc = false
  }

  assert {
    condition     = length(google_scc_v2_organization_notification_config.hallazgos_activos) == 0
    error_message = "Con habilitar_scc = false no debe crearse la notificación de SCC."
  }
}

run "perfiles_sin_permisos_de_iam" {
  command = plan

  assert {
    condition = alltrue([
      for perfil in ["cientifico_datos", "ingeniero_ml"] : alltrue([
        for rol in output.roles_por_perfil[perfil] : !contains(["roles/owner", "roles/editor", "roles/resourcemanager.projectIamAdmin", "roles/compute.networkAdmin"], rol)
      ])
    ])
    error_message = "Científicos e ingenieros ML no deben poder cambiar IAM ni crear redes."
  }

  assert {
    condition     = alltrue([for roles in values(output.roles_por_perfil) : !contains(roles, "roles/iam.serviceAccountUser")])
    error_message = "Ningún perfil debe usar cualquier cuenta de servicio del sandbox; 5-sandboxes da serviceAccountUser solo sobre las cuentas del equipo."
  }
}

run "org_id_invalido_falla" {
  command = plan

  variables {
    org_id = "abc123"
  }

  expect_failures = [var.org_id]
}

run "region_no_permitida_falla" {
  command = plan

  variables {
    regiones_permitidas = ["europe-west1"]
  }

  expect_failures = [var.regiones_permitidas]
}

run "grupo_invalido_falla" {
  command = plan

  variables {
    grupos = {
      plataforma  = "no-es-correo"
      seguridad   = "gcp-seguridad@empresa.com"
      auditoria   = "gcp-auditoria@empresa.com"
      facturacion = "gcp-facturacion@empresa.com"
    }
  }

  expect_failures = [var.grupos]
}

run "roles_del_pipeline_solo_en_su_proyecto" {
  command = plan

  variables {
    cuentas_pipeline = {
      "2-security" = "sa-2-security@redesaura-seed.iam.gserviceaccount.com"
      "3-networks" = "sa-3-networks@redesaura-seed.iam.gserviceaccount.com"
    }
  }

  assert {
    condition     = length([for m in google_project_iam_member.pipeline : m if m.project == "redesaura-net-hub" && m.member == "serviceAccount:sa-3-networks@redesaura-seed.iam.gserviceaccount.com"]) == 6
    error_message = "sa-3-networks debe recibir sus 6 roles solo en net-hub."
  }

  assert {
    condition     = toset([for m in google_project_iam_member.pipeline : m.role if m.project == "redesaura-security" && m.member == "serviceAccount:sa-2-security@redesaura-seed.iam.gserviceaccount.com"]) == toset(["roles/cloudkms.admin", "roles/secretmanager.admin", "roles/serviceusage.serviceUsageAdmin", "roles/iam.roleAdmin"])
    error_message = "sa-2-security debe recibir en security KMS, Secret Manager, Service Usage y roleAdmin (rol personalizado de las llaves)."
  }

  assert {
    condition     = length(google_project_iam_member.pipeline) == 10
    error_message = "No debe haber roles del pipeline en otros proyectos."
  }
}

run "sin_cuentas_no_hay_roles_del_pipeline" {
  command = plan

  assert {
    condition     = length(google_project_iam_member.pipeline) == 0 && length(google_project_iam_member.pipeline_red_sandboxes) == 0 && length(google_bigquery_dataset_iam_member.pipeline_facturacion) == 0
    error_message = "Sin cuentas_pipeline no debe asignarse ningún rol."
  }
}

run "logs_de_datos_solo_en_servicios_sensibles" {
  command = plan

  assert {
    condition     = google_organization_iam_audit_config.admin.service == "allServices"
    error_message = "ADMIN_READ debe registrarse en todos los servicios."
  }

  assert {
    condition     = !contains(keys(google_organization_iam_audit_config.datos), "allServices") && contains(keys(google_organization_iam_audit_config.datos), "storage.googleapis.com")
    error_message = "Los logs de datos deben limitarse a servicios con datos sensibles."
  }
}

run "roles_de_4_ai_platform_fuera_de_la_organizacion" {
  command = plan

  variables {
    cuentas_pipeline = {
      "4-ai-platform" = "sa-4-ai-platform@redesaura-seed.iam.gserviceaccount.com"
    }
  }

  assert {
    condition     = toset([for m in google_folder_iam_member.pipeline_ai_sandbox : m.role]) == toset(["roles/resourcemanager.projectCreator", "roles/modelarmor.floorSettingsAdmin"])
    error_message = "En ai-sandbox, sa-4-ai-platform solo crea proyectos y administra el piso de Model Armor."
  }

  assert {
    condition     = length(google_project_iam_member.pipeline) == 0 && google_project_iam_member.pipeline_iam_net_hub["4-ai-platform"].project == "redesaura-net-hub"
    error_message = "sa-4-ai-platform solo necesita un rol en net-hub."
  }

  assert {
    condition     = strcontains(google_project_iam_member.pipeline_iam_net_hub["4-ai-platform"].condition[0].expression, "hasOnly(['roles/container.hostServiceAgentUser'])")
    error_message = "En net-hub, sa-4-ai-platform solo puede dar roles/container.hostServiceAgentUser."
  }

  assert {
    condition     = length(google_tags_tag_key_iam_member.pipeline_sensibilidad) == 1
    error_message = "sa-4-ai-platform debe poder usar la tag sensibilidad."
  }

  assert {
    condition     = google_bigquery_dataset_iam_member.pipeline_facturacion[0].dataset_id == "facturacion" && google_bigquery_dataset_iam_member.pipeline_facturacion[0].role == "roles/bigquery.dataViewer" && google_bigquery_dataset_iam_member.pipeline_facturacion[0].member == "serviceAccount:sa-4-ai-platform@redesaura-seed.iam.gserviceaccount.com"
    error_message = "sa-4-ai-platform debe poder leer el dataset facturacion para crear la vista de costos."
  }
}

run "roles_de_5_sandboxes_fuera_de_la_organizacion" {
  command = plan

  variables {
    cuentas_pipeline = {
      "5-sandboxes" = "sa-5-sandboxes@redesaura-seed.iam.gserviceaccount.com"
    }
  }

  assert {
    condition     = toset([for m in google_folder_iam_member.pipeline_equipos : m.role]) == toset(["roles/resourcemanager.projectCreator", "roles/resourcemanager.projectDeleter"])
    error_message = "En equipos, sa-5-sandboxes solo crea y borra proyectos."
  }

  assert {
    condition     = alltrue([for m in google_folder_iam_member.pipeline_equipos : m.folder == "folders/999999999999"])
    error_message = "sa-5-sandboxes solo debe crear y borrar proyectos en la carpeta equipos."
  }

  assert {
    condition     = length(google_folder_iam_member.pipeline_ai_sandbox) == 0
    error_message = "sa-5-sandboxes no debe tener roles en ai-sandbox: podría borrar ai-platform o ai-data."
  }

  assert {
    condition     = length(google_project_iam_member.pipeline) == 0 && google_project_iam_member.pipeline_red_sandboxes[0].project == "redesaura-net-hub" && google_project_iam_member.pipeline_red_sandboxes[0].role == google_project_iam_custom_role.red_sandboxes.name
    error_message = "En net-hub, sa-5-sandboxes solo debe tener el rol personalizado de subredes y firewall, no networkAdmin ni securityAdmin."
  }

  assert {
    condition     = google_project_iam_custom_role.red_sandboxes.project == "redesaura-net-hub" && alltrue([for p in google_project_iam_custom_role.red_sandboxes.permissions : startswith(p, "compute.subnetworks.") || startswith(p, "compute.firewalls.") || contains(["compute.networks.get", "compute.networks.updatePolicy", "compute.regionOperations.get", "compute.globalOperations.get"], p)])
    error_message = "El rol de red de los sandboxes solo debe tocar subredes y reglas de firewall."
  }

  assert {
    condition     = alltrue([for p in google_project_iam_custom_role.red_sandboxes.permissions : !strcontains(p, "routes") && !strcontains(p, "IamPolicy") && p != "compute.networks.delete"])
    error_message = "El rol de red de los sandboxes no debe tocar rutas, IAM ni borrar la VPC."
  }

  assert {
    condition     = toset(google_project_iam_custom_role.iam_subredes_sandboxes.permissions) == toset(["compute.subnetworks.getIamPolicy", "compute.subnetworks.setIamPolicy"]) && google_project_iam_member.pipeline_iam_subredes_sandboxes[0].role == google_project_iam_custom_role.iam_subredes_sandboxes.name
    error_message = "El IAM de subredes debe ir en un rol aparte."
  }

  assert {
    condition     = google_project_iam_member.pipeline_iam_subredes_sandboxes[0].condition[0].expression == "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/compute.networkUser']) && resource.name.extract('subnetworks/{nombre}').startsWith('redesaura-aisbx-')"
    error_message = "sa-5-sandboxes solo debe poder dar networkUser y solo en subredes redesaura-aisbx-."
  }

  assert {
    condition     = length(google_project_iam_member.pipeline_iam_net_hub) == 0
    error_message = "sa-5-sandboxes no administra IAM de net-hub: da networkUser en la subred de cada equipo, no en todo el proyecto."
  }

  assert {
    condition     = length(google_tags_tag_key_iam_member.pipeline_sensibilidad) == 0
    error_message = "sa-5-sandboxes no necesita la tag sensibilidad."
  }
}

run "cost_guard_apaga_recursos_en_ai_sandbox" {
  command = plan

  variables {
    cuenta_cost_guard = "redesaura-cost-guard-fn@redesaura-ai-platform.iam.gserviceaccount.com"
  }

  assert {
    condition     = length(google_folder_iam_member.cost_guard) == 1 && google_folder_iam_member.cost_guard[0].role == google_organization_iam_custom_role.apagado_cost_guard.name
    error_message = "La función de cost-guard solo debe recibir el rol personalizado de apagado."
  }

  assert {
    condition = toset(google_organization_iam_custom_role.apagado_cost_guard.permissions) == toset([
      "compute.instances.list", "compute.instances.get", "compute.instances.stop", "compute.zoneOperations.get",
      "notebooks.instances.list", "notebooks.instances.get", "notebooks.instances.stop",
      "container.clusters.list", "container.clusters.get", "container.clusters.update", "container.operations.get",
      "aiplatform.endpoints.list", "aiplatform.endpoints.get", "aiplatform.endpoints.undeploy",
      "tpu.locations.list", "tpu.nodes.list", "tpu.nodes.get", "tpu.nodes.stop", "tpu.operations.get",
      "aiplatform.customJobs.list", "aiplatform.customJobs.cancel",
      "aiplatform.hyperparameterTuningJobs.list", "aiplatform.hyperparameterTuningJobs.cancel",
      "aiplatform.pipelineJobs.list", "aiplatform.pipelineJobs.cancel",
      "resourcemanager.projects.get",
    ])
    error_message = "El rol de apagado solo debe listar, leer, detener y cancelar; nada de borrar ni crear."
  }

  assert {
    condition     = alltrue([for p in google_organization_iam_custom_role.apagado_cost_guard.permissions : !endswith(p, ".delete") && !endswith(p, ".create") && !strcontains(p, "setIamPolicy")])
    error_message = "El rol de apagado no debe borrar, crear ni cambiar IAM."
  }

  assert {
    condition     = google_folder_iam_member.cost_guard[0].folder == "folders/999999999999" && google_folder_iam_member.cost_guard[0].member == "serviceAccount:redesaura-cost-guard-fn@redesaura-ai-platform.iam.gserviceaccount.com"
    error_message = "El rol de cost-guard debe darse solo en la carpeta equipos, nunca en ai-sandbox (ai-platform y ai-data)."
  }
}

run "sin_cuenta_cost_guard_no_hay_roles" {
  command = plan

  assert {
    condition     = length(google_folder_iam_member.cost_guard) == 0
    error_message = "En la primera pasada (sin 4-ai-platform) no debe darse ningún rol a cost-guard."
  }
}

run "cuenta_cost_guard_invalida_falla" {
  command = plan

  variables {
    cuenta_cost_guard = "cost-guard@gmail.com"
  }

  expect_failures = [var.cuenta_cost_guard]
}

run "modelos_permitidos_en_ai_sandbox" {
  command = plan

  assert {
    condition     = module.modelos_permitidos.politica == "${google_folder.ai_sandbox.name}/policies/vertexai.allowedModels"
    error_message = "La política de modelos debe aplicarse sobre la carpeta ai-sandbox."
  }

  assert {
    condition     = var.allowed_models == tolist(["gemini", "gemma", "llama"])
    error_message = "Por defecto se permiten las familias gemini, gemma y llama."
  }

  assert {
    condition = alltrue([for v in [
      "publishers/google/models/gemini-3.5-flash:predict",
      "publishers/google/models/gemma3:deploy",
      "publishers/meta/models/llama3-3:deploy",
    ] : contains(module.modelos_permitidos.valores_permitidos, v)])
    error_message = "La política debe incluir modelos de gemini, gemma y llama."
  }

  assert {
    condition     = length([for v in module.modelos_permitidos.valores_permitidos : v if startswith(v, "publishers/mistralai/")]) == 0
    error_message = "mistral no está en las familias por defecto."
  }
}

run "modelos_permitidos_vacio_falla" {
  command = plan

  variables {
    allowed_models = []
  }

  expect_failures = [var.allowed_models]
}

run "organizacion_sin_cloud_identity_con_un_solo_usuario" {
  command = plan

  variables {
    dominio = "gmail.com"
    grupos = {
      plataforma  = "user:ana@gmail.com"
      seguridad   = "user:ana@gmail.com"
      auditoria   = "user:ana@gmail.com"
      facturacion = "user:ana@gmail.com"
    }
  }

  assert {
    condition     = alltrue([for m in google_organization_iam_member.grupos : m.member == "user:ana@gmail.com"])
    error_message = "Un grupo con prefijo user: debe usarse tal cual."
  }

  assert {
    condition     = length(google_organization_iam_member.grupos) == length(distinct([for m in google_organization_iam_member.grupos : m.role])) && length(google_project_iam_member.grupos) == length(distinct([for m in google_project_iam_member.grupos : m.role]))
    error_message = "Si varias funciones son el mismo miembro, cada rol se le da una sola vez."
  }

  assert {
    condition     = keys(google_essential_contacts_contact.org) == ["ana@gmail.com"] && length(google_essential_contacts_contact.org["ana@gmail.com"].notification_category_subscriptions) == 6
    error_message = "Debe quedar un solo contacto, sin prefijo y con las seis categorías sin repetir."
  }
}

run "logging_dentro_de_security" {
  command = plan

  variables {
    proyecto_logging_separado  = false
    politica_borrado_proyectos = "DELETE"
  }

  assert {
    condition     = toset(keys(google_project.common)) == toset(["net-hub", "security"])
    error_message = "Sin proyecto logging aparte solo deben existir net-hub y security."
  }

  assert {
    condition     = google_logging_project_bucket_config.auditoria.project == google_project.common["security"].project_id && google_bigquery_dataset.facturacion.project == google_project.common["security"].project_id
    error_message = "El bucket de auditoría y el dataset de facturación deben vivir en security."
  }

  assert {
    condition     = contains([for a in values(google_project_service.common) : a.service if a.project == google_project.common["security"].project_id], "bigquery.googleapis.com")
    error_message = "security debe activar también las APIs de logging (BigQuery)."
  }

  assert {
    condition     = output.proyectos["logging"] == output.proyectos["security"]
    error_message = "La salida proyectos[\"logging\"] debe apuntar a security para no romper el contrato."
  }

  assert {
    condition     = alltrue([for p in values(google_project.common) : p.deletion_policy == "DELETE"])
    error_message = "politica_borrado_proyectos debe llegar a los proyectos de common."
  }
}
