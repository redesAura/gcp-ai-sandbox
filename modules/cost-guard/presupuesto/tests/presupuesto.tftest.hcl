mock_provider "google" {}
mock_provider "google-beta" {}

variables {
  billing_account = "ABCDEF-012345-6789AB"
  proyecto        = "redesaura-aisbx-analitica"
  numero_proyecto = "123456789012"
  monto_usd       = 3000
  topico          = "projects/redesaura-ai-platform/topics/redesaura-cost-guard-avisos"
}

run "umbrales_por_defecto_y_aviso_al_topico" {
  command = plan

  assert {
    condition     = [for r in google_billing_budget.sandbox.threshold_rules : r.threshold_percent] == [0.5, 0.8, 1.0]
    error_message = "Los umbrales por defecto deben ser 50, 80 y 100 %."
  }

  assert {
    condition     = alltrue([for r in google_billing_budget.sandbox.threshold_rules : r.spend_basis == "CURRENT_SPEND"])
    error_message = "Los umbrales deben medir el gasto real."
  }

  assert {
    condition     = google_billing_budget.sandbox.all_updates_rule[0].pubsub_topic == "projects/redesaura-ai-platform/topics/redesaura-cost-guard-avisos"
    error_message = "El presupuesto debe publicar en el tópico de cost-guard."
  }

  assert {
    condition     = google_billing_budget.sandbox.all_updates_rule[0].schema_version == "1.0"
    error_message = "El aviso debe usar el esquema 1.0 que lee la función."
  }
}

run "filtra_el_proyecto_y_el_mes_en_la_moneda_de_la_cuenta" {
  command = plan

  assert {
    condition     = google_billing_budget.sandbox.budget_filter[0].projects == toset(["projects/123456789012"]) && google_billing_budget.sandbox.budget_filter[0].calendar_period == "MONTH"
    error_message = "El presupuesto debe ser mensual y solo del proyecto del sandbox."
  }

  assert {
    condition     = google_billing_budget.sandbox.amount[0].specified_amount[0].units == "3000"
    error_message = "El monto debe ser monto_usd."
  }

  assert {
    condition     = var.moneda == null
    error_message = "Por defecto no se fija moneda: se usa la de la cuenta de facturación."
  }
}

run "moneda_explicita" {
  command = plan

  variables {
    moneda = "MXN"
  }

  assert {
    condition     = google_billing_budget.sandbox.amount[0].specified_amount[0].currency_code == "MXN"
    error_message = "Si se da moneda, el monto debe ir en esa moneda."
  }
}

run "moneda_invalida_falla" {
  command = plan

  variables {
    moneda = "pesos"
  }

  expect_failures = [var.moneda]
}

run "nombre_visible_termina_con_el_proyecto" {
  command = plan

  assert {
    condition     = google_billing_budget.sandbox.display_name == "presupuesto redesaura-aisbx-analitica"
    error_message = "El nombre por defecto debe terminar con el ID del proyecto."
  }
}

run "nombre_visible_propio" {
  command = plan

  variables {
    nombre_visible = "Analitica redesaura-aisbx-analitica"
  }

  assert {
    condition     = output.nombre_visible == "Analitica redesaura-aisbx-analitica"
    error_message = "Se debe respetar el nombre visible."
  }
}

run "nombre_visible_sin_proyecto_falla" {
  command = plan

  variables {
    nombre_visible = "Presupuesto analitica"
  }

  expect_failures = [var.nombre_visible]
}

run "umbrales_sin_100_falla" {
  command = plan

  variables {
    umbrales = [0.5, 0.9]
  }

  expect_failures = [var.umbrales]
}

run "monto_cero_falla" {
  command = plan

  variables {
    monto_usd = 0
  }

  expect_failures = [var.monto_usd]
}

run "topico_invalido_falla" {
  command = plan

  variables {
    topico = "redesaura-cost-guard-avisos"
  }

  expect_failures = [var.topico]
}
