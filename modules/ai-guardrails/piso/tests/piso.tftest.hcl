mock_provider "google" {}
mock_provider "google-beta" {}

run "en_un_proyecto_se_conecta_a_vertex" {
  command = plan

  variables {
    padre = "projects/redesaura-aisbx-alfa"
  }

  assert {
    condition     = google_model_armor_floorsetting.piso.integrated_services == tolist(["AI_PLATFORM"]) && google_model_armor_floorsetting.piso.ai_platform_floor_setting[0].inspect_and_block == true
    error_message = "En un proyecto el piso debe bloquear las llamadas de Vertex AI."
  }
}

run "en_una_carpeta_solo_define_filtros" {
  command = plan

  variables {
    padre = "folders/123456789"
  }

  assert {
    condition     = google_model_armor_floorsetting.piso.integrated_services == null && length(google_model_armor_floorsetting.piso.ai_platform_floor_setting) == 0
    error_message = "En una carpeta Google no acepta integrated_services."
  }

  assert {
    condition     = google_model_armor_floorsetting.piso.filter_config[0].pi_and_jailbreak_filter_settings[0].filter_enforcement == "ENABLED"
    error_message = "El filtro de inyección de prompts debe estar activo."
  }
}

run "padre_invalido_falla" {
  command = plan

  variables {
    padre = "redesaura-aisbx-alfa"
  }

  expect_failures = [var.padre]
}
