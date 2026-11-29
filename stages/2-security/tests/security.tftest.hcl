mock_provider "google" {}
mock_provider "google-beta" {}

variables {
  org_id          = "123456789012"
  prefijo_empresa = "redesaura"

  proyecto_seguridad = {
    id     = "redesaura-security"
    numero = "111111111111"
  }

  proyectos_ia = {
    ai-platform = {
      numero    = "222222222222"
      servicios = ["storage", "bigquery", "compute", "aiplatform", "artifactregistry", "pubsub"]
    }
    ai-data = {
      numero    = "333333333333"
      servicios = ["storage", "bigquery"]
    }
  }

  proyectos_perimetro_extra = {
    net-hub = "444444444444"
    logging = "777777777777"
  }

  carpeta_ai_sandbox = "folders/555555555555"
  carpeta_common     = "folders/666666666666"

  cuentas_pipeline = {
    "2-security"  = "sa-2-security@redesaura-seed.iam.gserviceaccount.com"
    "5-sandboxes" = "sa-5-sandboxes@redesaura-seed.iam.gserviceaccount.com"
  }
}

run "llaves_en_ambas_regiones" {
  command = plan

  assert {
    condition     = length(module.kms.llaves) == 2 && alltrue([for u in ["us-central1", "us-east4"] : contains(keys(module.kms.llaves), u)])
    error_message = "Debe haber un key ring en us-central1 y otro en us-east4."
  }

  assert {
    condition     = alltrue([for s in ["storage", "bigquery", "compute", "aiplatform", "secretmanager"] : contains(keys(module.kms.llaves["us-central1"]), s)])
    error_message = "Faltan llaves CMEK para buckets, BigQuery, discos, Vertex AI o Secret Manager."
  }
}

run "agentes_de_ia_pueden_cifrar" {
  command = plan

  assert {
    condition     = contains(local.encriptadores["aiplatform"], "serviceAccount:service-222222222222@gcp-sa-aiplatform.iam.gserviceaccount.com")
    error_message = "El agente de Vertex AI de ai-platform debe poder usar su llave."
  }

  assert {
    condition     = contains(local.encriptadores["storage"], "serviceAccount:service-333333333333@gs-project-accounts.iam.gserviceaccount.com")
    error_message = "El agente de Cloud Storage de ai-data debe poder usar su llave."
  }

  assert {
    condition     = contains(local.encriptadores["bigquery"], "serviceAccount:bq-333333333333@bigquery-encryption.iam.gserviceaccount.com")
    error_message = "El agente de BigQuery de ai-data debe poder usar su llave."
  }

  assert {
    condition     = local.encriptadores["secretmanager"] == tolist(["serviceAccount:service-111111111111@gcp-sa-secretmanager.iam.gserviceaccount.com"])
    error_message = "Solo el agente de Secret Manager del proyecto security usa la llave secretmanager."
  }
}

run "llave_de_cloud_run" {
  command = plan

  variables {
    proyectos_ia = {
      ai-platform = {
        numero    = "222222222222"
        servicios = ["run"]
      }
    }
  }

  assert {
    condition     = alltrue([for u in ["us-central1", "us-east4"] : contains(keys(module.kms.llaves[u]), "run")])
    error_message = "Debe existir la llave run en ambas regiones para los servicios de Cloud Run."
  }

  assert {
    condition     = contains(local.encriptadores["run"], "serviceAccount:service-222222222222@serverless-robot-prod.iam.gserviceaccount.com")
    error_message = "El agente de Cloud Run debe poder usar la llave run."
  }
}

run "solo_agentes_de_servicios_activos" {
  command = plan

  assert {
    condition     = length(local.encriptadores["run"]) == 0 && length(local.encriptadores["dataflow"]) == 0
    error_message = "Ningún proyecto activa Cloud Run ni Dataflow; sus agentes no existen y no deben recibir permisos."
  }

  assert {
    condition     = local.encriptadores["aiplatform"] == tolist(["serviceAccount:service-222222222222@gcp-sa-aiplatform.iam.gserviceaccount.com"])
    error_message = "ai-data no activa Vertex AI; solo el agente de ai-platform debe usar la llave aiplatform."
  }

  assert {
    condition     = alltrue([for m in local.encriptadores["compute"] : !strcontains(m, "333333333333")])
    error_message = "ai-data no lista compute; sus agentes de cómputo, GKE y Notebooks no deben recibir permisos."
  }

  assert {
    condition     = length(local.encriptadores["compute"]) == 3
    error_message = "ai-platform debe dar la llave compute a los agentes de Compute Engine, GKE y Notebooks."
  }
}

run "funciones_compilan_en_repositorio_cmek" {
  command = plan

  assert {
    condition = toset(local.encriptadores["artifactregistry"]) == toset([
      "serviceAccount:service-222222222222@gcp-sa-artifactregistry.iam.gserviceaccount.com",
      "serviceAccount:service-222222222222@gcf-admin-robot.iam.gserviceaccount.com",
      "serviceAccount:service-222222222222@serverless-robot-prod.iam.gserviceaccount.com",
      "serviceAccount:service-222222222222@gs-project-accounts.iam.gserviceaccount.com",
    ])
    error_message = "Los agentes de Artifact Registry, Cloud Functions, Cloud Run y Cloud Storage de ai-platform deben poder usar la llave artifactregistry."
  }

  assert {
    condition     = alltrue([for m in local.encriptadores["artifactregistry"] : !strcontains(m, "333333333333")])
    error_message = "ai-data no lista artifactregistry; sus agentes no deben recibir la llave."
  }
}

run "sandboxes_conceden_llaves_sin_ser_admin" {
  command = plan

  assert {
    condition     = toset(google_project_iam_custom_role.concesor_llaves.permissions) == toset(["cloudkms.cryptoKeys.get", "cloudkms.cryptoKeys.getIamPolicy", "cloudkms.cryptoKeys.setIamPolicy"]) && google_project_iam_custom_role.concesor_llaves.project == "redesaura-security"
    error_message = "El rol concesorLlaves solo debe leer llaves y cambiar su política de IAM, y vivir en el proyecto security."
  }

  assert {
    condition     = length(google_kms_crypto_key_iam_member.concesor_sandboxes) == 14 && alltrue([for m in google_kms_crypto_key_iam_member.concesor_sandboxes : m.member == "serviceAccount:sa-5-sandboxes@redesaura-seed.iam.gserviceaccount.com"])
    error_message = "sa-5-sandboxes debe recibir el rol concesor en las 7 llaves de los sandboxes de cada región."
  }

  assert {
    condition     = alltrue([for k in keys(google_kms_crypto_key_iam_member.concesor_sandboxes) : !contains(["secretmanager", "logging", "dataflow"], split("/", k)[1])])
    error_message = "sa-5-sandboxes no debe poder tocar el IAM de las llaves de Secret Manager, logging ni Dataflow."
  }

  assert {
    condition     = alltrue([for m in google_kms_crypto_key_iam_member.concesor_sandboxes : m.condition[0].expression == "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/cloudkms.cryptoKeyEncrypterDecrypter'])"])
    error_message = "sa-5-sandboxes solo debe poder dar cryptoKeyEncrypterDecrypter sobre las llaves."
  }
}

run "sin_cuenta_de_sandboxes_no_hay_concesor" {
  command = plan

  variables {
    cuentas_pipeline = {
      "2-security" = "sa-2-security@redesaura-seed.iam.gserviceaccount.com"
    }
  }

  assert {
    condition     = length(google_kms_crypto_key_iam_member.concesor_sandboxes) == 0
    error_message = "Sin la cuenta de 5-sandboxes no debe darse el rol concesor."
  }
}

run "servicio_desconocido_falla" {
  command = plan

  variables {
    proyectos_ia = {
      ai-data = {
        numero    = "333333333333"
        servicios = ["storage", "dlp"]
      }
    }
  }

  expect_failures = [var.proyectos_ia]
}

run "agente_de_secret_manager_se_crea" {
  command = plan

  assert {
    condition     = google_project_service_identity.secretmanager.project == "redesaura-security" && google_project_service_identity.secretmanager.service == "secretmanager.googleapis.com"
    error_message = "El agente de Secret Manager del proyecto security debe crearse antes de darle permisos sobre la llave."
  }
}

run "secretos_cifrados_con_cmek" {
  command = apply # con mock es simulado, no crea nada

  assert {
    condition = alltrue([
      for s in google_secret_manager_secret.secreto :
      s.replication[0].user_managed[0].replicas[0].customer_managed_encryption[0].kms_key_name == module.kms.llaves["us-central1"]["secretmanager"]
    ])
    error_message = "Cada secreto debe cifrarse con la llave secretmanager de la región principal."
  }

  assert {
    condition     = alltrue([for s in google_secret_manager_secret.secreto : s.replication[0].user_managed[0].replicas[0].location == "us-central1"])
    error_message = "Los secretos solo deben replicarse en la región principal."
  }
}

run "secretos_sin_valor_en_codigo" {
  command = plan

  assert {
    condition     = length(google_secret_manager_secret.secreto) == 2
    error_message = "Se esperan los secretos vpn-psk y huggingface-token."
  }

  assert {
    condition     = google_secret_manager_secret.secreto["vpn-psk"].secret_id == "redesaura-vpn-psk"
    error_message = "El secreto debe llamarse <prefijo>-<nombre>."
  }
}

run "lector_de_secreto" {
  command = plan

  variables {
    secretos = {
      vpn-psk = {
        descripcion = "PSK"
        lectores    = ["serviceAccount:sa-3-networks@redesaura-seed.iam.gserviceaccount.com"]
      }
    }
  }

  assert {
    condition     = google_secret_manager_secret_iam_member.lector["vpn-psk/serviceAccount:sa-3-networks@redesaura-seed.iam.gserviceaccount.com"].role == "roles/secretmanager.secretAccessor"
    error_message = "3-networks debe poder leer la PSK de la VPN."
  }
}

run "perimetro_protege_proyectos_de_ia" {
  command = plan

  assert {
    condition     = length(local.proyectos_perimetro) == 5
    error_message = "El perímetro debe incluir security, ai-platform, ai-data, net-hub y logging."
  }

  assert {
    condition     = alltrue([for n in ["111111111111", "222222222222", "333333333333", "444444444444", "777777777777"] : contains(values(local.proyectos_perimetro), n)])
    error_message = "Falta un proyecto dentro del perímetro."
  }
}

run "perimetro_admite_solo_pipeline" {
  command = plan

  assert {
    condition     = toset(local.identidades_pipeline) == toset(["serviceAccount:sa-2-security@redesaura-seed.iam.gserviceaccount.com", "serviceAccount:sa-5-sandboxes@redesaura-seed.iam.gserviceaccount.com"])
    error_message = "El ingreso debe limitarse a las cuentas de servicio del pipeline."
  }

  assert {
    condition     = contains(local.reglas_ingreso["pipeline-terraform"].identidades, "serviceAccount:sa-5-sandboxes@redesaura-seed.iam.gserviceaccount.com")
    error_message = "sa-5-sandboxes debe poder entrar al perímetro para crear los recursos de cada sandbox."
  }
}

run "perimetro_admite_notificaciones_scc" {
  command = plan

  assert {
    condition     = local.reglas_ingreso["notificaciones-scc"].identidades == ["serviceAccount:service-org-123456789012@gcp-sa-scc-notification.iam.gserviceaccount.com"]
    error_message = "El agente de notificaciones de SCC de la organización debe poder entrar al perímetro."
  }

  assert {
    condition     = local.reglas_ingreso["notificaciones-scc"].servicios == ["pubsub.googleapis.com"] && local.reglas_ingreso["notificaciones-scc"].recursos_destino == ["projects/111111111111"]
    error_message = "El ingreso de SCC debe limitarse a Pub/Sub en el proyecto security."
  }
}

run "perimetro_admite_cuentas_de_plan" {
  command = plan

  variables {
    cuentas_plan = {
      "2-security"  = "sa-plan-2-security@redesaura-seed.iam.gserviceaccount.com"
      "5-sandboxes" = "sa-plan-5-sandboxes@redesaura-seed.iam.gserviceaccount.com"
    }
  }

  assert {
    condition     = toset(local.reglas_ingreso["plan-terraform"].identidades) == toset(["serviceAccount:sa-plan-2-security@redesaura-seed.iam.gserviceaccount.com", "serviceAccount:sa-plan-5-sandboxes@redesaura-seed.iam.gserviceaccount.com"])
    error_message = "Las cuentas de plan deben poder entrar al perímetro para el plan de los PR y el drift."
  }

  assert {
    condition     = local.reglas_ingreso["plan-terraform"].servicios == ["*"]
    error_message = "Las cuentas de plan deben poder leer todos los servicios restringidos."
  }
}

run "sin_cuentas_de_plan_no_hay_regla_abierta" {
  command = plan

  assert {
    condition     = !contains(keys(local.reglas_ingreso), "plan-terraform")
    error_message = "Sin cuentas de plan no debe existir una regla de ingreso sin identidades."
  }
}

run "perimetro_admite_avisos_de_presupuesto" {
  command = plan

  assert {
    condition     = local.reglas_ingreso["avisos-presupuesto"].identidades == ["serviceAccount:billing-budget-alert@system.gserviceaccount.com"]
    error_message = "Cloud Billing debe poder publicar los avisos de presupuesto dentro del perímetro."
  }

  assert {
    condition     = local.reglas_ingreso["avisos-presupuesto"].servicios == ["pubsub.googleapis.com"] && local.reglas_ingreso["avisos-presupuesto"].recursos_destino == ["projects/222222222222"]
    error_message = "Los avisos de presupuesto solo deben entrar a Pub/Sub del proyecto ai-platform."
  }
}

run "perimetro_sin_storage_falla" {
  command = plan

  variables {
    servicios_restringidos = ["aiplatform.googleapis.com", "bigquery.googleapis.com"]
  }

  expect_failures = [var.servicios_restringidos]
}

run "vpc_alcanza_apis_de_identidad" {
  command = plan

  assert {
    condition     = alltrue([for s in ["RESTRICTED-SERVICES", "iamcredentials.googleapis.com", "sts.googleapis.com", "containerfilesystem.googleapis.com"] : contains(var.servicios_accesibles_vpc, s)])
    error_message = "Desde la VPC deben alcanzarse los servicios restringidos y las APIs de identidad e imágenes que usan las cargas."
  }
}

run "vpc_sin_servicios_restringidos_falla" {
  command = plan

  variables {
    servicios_accesibles_vpc = ["sts.googleapis.com"]
  }

  expect_failures = [var.servicios_accesibles_vpc]
}

run "access_policy_existente" {
  command = plan

  variables {
    access_policy_id = "987654321"
  }

  assert {
    condition     = module.vpc_sc.perimetro == "accessPolicies/987654321/servicePerimeters/redesaura_aisbx"
    error_message = "El perímetro debe crearse en la access policy existente."
  }
}

run "sin_proyectos_de_ia_todavia" {
  command = plan

  variables {
    proyectos_ia              = {}
    proyectos_perimetro_extra = {}
  }

  assert {
    condition     = local.proyectos_perimetro == { security = "111111111111" }
    error_message = "Antes de 4-ai-platform el perímetro solo debe contener el proyecto security."
  }

  assert {
    condition     = length(local.encriptadores["aiplatform"]) == 0 && length(local.encriptadores["secretmanager"]) == 1
    error_message = "Sin proyectos de IA solo el agente de Secret Manager recibe permisos sobre las llaves."
  }

  assert {
    condition     = !contains(keys(local.reglas_ingreso), "avisos-presupuesto")
    error_message = "Sin ai-platform no hay tópico de cost-guard al que dejar entrar los avisos de presupuesto."
  }
}

run "prioridades_de_firewall_unicas" {
  command = plan

  variables {
    rangos_produccion = ["10.200.0.0/16"]
  }

  assert {
    condition     = length(distinct([for r in values(merge(local.reglas_produccion, local.reglas_base)) : r.prioridad])) == length(merge(local.reglas_produccion, local.reglas_base))
    error_message = "Cada regla necesita una prioridad distinta, también entre ingreso y egreso."
  }
}

run "firewall_niega_todo_al_final" {
  command = plan

  assert {
    condition     = local.reglas_base["deny-egreso-todo"].accion == "deny" && local.reglas_base["deny-egreso-todo"].prioridad == 65001
    error_message = "Debe existir un deny de egreso a 0.0.0.0/0 con la menor prioridad."
  }

  assert {
    condition     = local.reglas_base["deny-ingreso-todo"].accion == "deny" && local.reglas_base["deny-ingreso-todo"].rangos_origen == ["0.0.0.0/0"]
    error_message = "Debe existir un deny de ingreso desde Internet."
  }
}

run "firewall_salida_solo_a_dominios_permitidos" {
  command = plan

  assert {
    condition     = contains(local.reglas_base["allow-egreso-dominios-permitidos"].fqdns_destino, "pypi.org") && contains(local.reglas_base["allow-egreso-dominios-permitidos"].fqdns_destino, "huggingface.co")
    error_message = "La lista de salida debe incluir PyPI y Hugging Face."
  }

  assert {
    condition     = local.reglas_base["allow-egreso-dominios-permitidos"].prioridad < local.reglas_base["deny-egreso-todo"].prioridad
    error_message = "La lista de dominios debe evaluarse antes del deny final."
  }
}

run "firewall_bloquea_produccion" {
  command = plan

  variables {
    rangos_produccion = ["10.200.0.0/16"]
  }

  assert {
    condition     = local.reglas_produccion["deny-egreso-produccion"].rangos_destino == tolist(["10.200.0.0/16"])
    error_message = "El egreso hacia producción debe estar bloqueado."
  }

  assert {
    condition     = local.reglas_produccion["deny-egreso-produccion"].prioridad < local.reglas_base["delegar-egreso-interno"].prioridad
    error_message = "El bloqueo a producción debe evaluarse antes que el tráfico interno."
  }
}

run "region_no_permitida_falla" {
  command = plan

  variables {
    ubicaciones_kms = ["us-central1", "europe-west1"]
  }

  expect_failures = [var.ubicaciones_kms]
}

run "firewall_asociado_a_ai_sandbox_y_common" {
  command = plan

  assert {
    condition     = local.asociaciones_firewall == { ai-sandbox = "folders/555555555555", common = "folders/666666666666" }
    error_message = "La política debe asociarse a ai-sandbox y a common, donde está net-hub, host de la Shared VPC."
  }
}

run "carpeta_common_invalida_falla" {
  command = plan

  variables {
    carpeta_common = "666666666666"
  }

  expect_failures = [var.carpeta_common]
}

run "sink_de_auditoria_entra_al_perimetro" {
  command = plan

  assert {
    condition     = local.reglas_ingreso["sink-auditoria"].identidades == ["serviceAccount:service-org-123456789012@gcp-sa-logging.iam.gserviceaccount.com"]
    error_message = "El sink de auditoría de la organización debe poder escribir en el proyecto logging."
  }

  assert {
    condition     = local.reglas_ingreso["sink-auditoria"].servicios == ["logging.googleapis.com"] && local.reglas_ingreso["sink-auditoria"].recursos_destino == ["projects/777777777777"]
    error_message = "La regla del sink solo debe abrir Cloud Logging hacia el proyecto logging."
  }
}

run "sin_scc_activado_no_hay_regla_de_su_agente" {
  command = plan

  variables {
    habilitar_scc = false
  }

  assert {
    condition     = !contains(keys(local.reglas_ingreso), "notificaciones-scc")
    error_message = "Sin SCC activado, el perímetro no debe mencionar a su agente (aún no existe)."
  }
}

run "sink_de_auditoria_con_logging_dentro_de_security" {
  command = plan

  variables {
    proyectos_perimetro_extra = { net-hub = "444444444444" }
    numero_proyecto_logging   = "111111111111"
  }

  assert {
    condition     = local.reglas_ingreso["sink-auditoria"].recursos_destino == ["projects/111111111111"]
    error_message = "La regla del sink de auditoría debe apuntar al proyecto donde quedó el bucket."
  }
}

run "cloud_build_de_funciones_entra_por_regla" {
  command = plan

  variables {
    cuentas_build = ["redesaura-cost-guard-bd@redesaura-ai-platform.iam.gserviceaccount.com"]
  }

  assert {
    condition     = local.reglas_ingreso["build-funciones"].identidades == ["serviceAccount:redesaura-cost-guard-bd@redesaura-ai-platform.iam.gserviceaccount.com"] && contains(local.reglas_ingreso["build-funciones"].servicios, "artifactregistry.googleapis.com")
    error_message = "La cuenta de build de cost-guard debe poder escribir su imagen y sus logs desde fuera de la red del perímetro."
  }
}

run "cost_guard_entra_a_los_sandboxes_por_regla" {
  command = plan

  variables {
    cuentas_cost_guard = ["redesaura-cost-guard-fn@redesaura-ai-platform.iam.gserviceaccount.com"]
  }

  assert {
    condition     = local.reglas_ingreso["apagado-cost-guard"].identidades == ["serviceAccount:redesaura-cost-guard-fn@redesaura-ai-platform.iam.gserviceaccount.com"] && contains(local.reglas_ingreso["apagado-cost-guard"].servicios, "notebooks.googleapis.com")
    error_message = "La función de cost-guard debe poder detener Workbench, GPU, endpoints y trabajos en los sandboxes con el perímetro aplicado."
  }
}

run "exportacion_de_facturacion_entra_por_regla" {
  command = plan

  variables {
    identidades_facturacion = ["serviceAccount:exportacion@ejemplo.iam.gserviceaccount.com"]
  }

  assert {
    condition     = local.reglas_ingreso["exportacion-facturacion"].recursos_destino == ["projects/777777777777"] && local.reglas_ingreso["exportacion-facturacion"].servicios == ["bigquery.googleapis.com"]
    error_message = "La exportación de facturación debe entrar solo a BigQuery del proyecto de logging."
  }
}
