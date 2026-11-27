package main_test

import rego.v1

import data.main

now := time.parse_ns("2006-01-02", "2026-11-27")

path := "stages/5-sandboxes/teams/analitica.yaml"

base := {
	"team": "analitica",
	"owner_group": "gcp-ai-analitica@empresa.com",
	"expires": "2027-03-31",
	"monthly_budget_usd": 3000,
	"subnet_index": 0,
	"gpu_quota": {"nvidia-l4": 4, "nvidia-a100": 1},
	"accelerator_approval": "",
	"allowed_services": ["workbench", "vertex-training", "vertex-endpoints", "vector-search"],
	"data_access": ["curated/ventas", "curated/clientes_anon"],
	"groups": {
		"cientifico_datos": ["gcp-ai-analitica-ds@empresa.com"],
		"ingeniero_ml": ["gcp-ai-analitica-ml@empresa.com"],
		"revisor": ["gcp-ai-analitica-rev@empresa.com"],
	},
}

with_fields(fields) := object.union(base, fields)

denials(files) := result if {
	result := main.deny with input as files with time.now_ns as now
}

denied(c, fragment) if {
	some m in denials([{"path": path, "contents": c}])
	contains(m, fragment)
}

allowed(c) if count(denials([{"path": path, "contents": c}])) == 0

test_base_file_passes if allowed(base)

test_minimal_file_passes if {
	allowed({
		"team": "analitica",
		"owner_group": "gcp-ai-analitica@empresa.com",
		"expires": "2027-03-31",
		"monthly_budget_usd": 3000,
		"subnet_index": 31,
	})
}

test_non_map_file_rejected if {
	some m in denials([{"path": path, "contents": null}])
	contains(m, "mapa YAML")
}

test_each_required_key_rejected_when_missing if {
	every key in main.required_keys {
		denied(object.remove(base, [key]), sprintf("falta el campo obligatorio %s", [key]))
	}
}

test_null_required_key_rejected if denied(with_fields({"expires": null}), "falta el campo obligatorio expires")

test_unknown_key_rejected if denied(with_fields({"expire": "2027-03-31"}), "campo desconocido expire")

test_team_format_rejected if {
	denied(with_fields({"team": "Analitica"}), "2 a 13 caracteres")
	denied(with_fields({"team": "a"}), "2 a 13 caracteres")
	denied(with_fields({"team": "analitica-avanzada"}), "2 a 13 caracteres")
	denied(with_fields({"team": "ana_litica"}), "2 a 13 caracteres")
	denied(with_fields({"team": "1analitica"}), "empezar con letra")
	denied(with_fields({"team": "analitica-"}), "no terminar en guion")
}

test_team_two_chars_allowed if {
	c := object.union(base, {"team": "ab"})
	count(denials([{"path": "stages/5-sandboxes/teams/ab.yaml", "contents": c}])) == 0
}

test_team_must_match_file_name if denied(with_fields({"team": "ventas"}), "nombre del archivo")

test_yml_extension_rejected if {
	some m in denials([{"path": "stages/5-sandboxes/teams/analitica.yml", "contents": base}])
	contains(m, "extensión .yaml")
}

test_owner_group_must_be_email if {
	denied(with_fields({"owner_group": "gcp-ai-analitica"}), "owner_group")
	denied(with_fields({"owner_group": 42}), "owner_group")
}

test_owner_group_must_be_lowercase if denied(with_fields({"owner_group": "GCP-AI-Analitica@empresa.com"}), "minúsculas")

test_expires_format_rejected if {
	denied(with_fields({"expires": "31/03/2027"}), "AAAA-MM-DD")
	denied(with_fields({"expires": "2027-02-30"}), "AAAA-MM-DD")
	denied(with_fields({"expires": 20270331}), "AAAA-MM-DD")
}

test_expires_in_past_rejected if denied(with_fields({"expires": "2026-11-01"}), "fecha futura")

test_expired_file_outside_pr_ignored if {
	expired := object.union(base, {"expires": "2026-11-01"})
	result := main.deny with input as [{"path": path, "contents": expired}]
		with time.now_ns as now
		with data.changed_team_files as ["stages/5-sandboxes/teams/ventas.yaml"]
	count(result) == 0
}

test_expired_file_in_pr_rejected if {
	expired := object.union(base, {"expires": "2026-11-01"})
	some m in main.deny with input as [{"path": path, "contents": expired}]
		with time.now_ns as now
		with data.changed_team_files as [path]
	contains(m, "fecha futura")
}

test_expires_today_rejected if denied(with_fields({"expires": "2026-11-27"}), "fecha futura")

test_expires_tomorrow_allowed if allowed(with_fields({"expires": "2026-11-28"}))

test_expires_timestamp_allowed if allowed(with_fields({"expires": "2027-03-31T00:00:00Z"}))

test_budget_must_be_positive if {
	denied(with_fields({"monthly_budget_usd": 0}), "mayor que 0")
	denied(with_fields({"monthly_budget_usd": -10}), "mayor que 0")
	denied(with_fields({"monthly_budget_usd": "3000"}), "mayor que 0")
}

test_budget_must_be_integer if denied(with_fields({"monthly_budget_usd": 2500.5}), "entero mayor que 0")

test_budget_above_max_rejected if denied(with_fields({"monthly_budget_usd": 10001}), "supera el máximo")

test_budget_at_max_allowed if allowed(with_fields({"monthly_budget_usd": 10000}))

test_budget_max_comes_from_data if {
	some m in main.deny with input as [{"path": path, "contents": base}]
		with time.now_ns as now
		with data.max_monthly_budget_usd as 2000
	contains(m, "supera el máximo de 2000")
}

test_subnet_index_range_rejected if {
	denied(with_fields({"subnet_index": 32}), "subnet_index debe ser un entero")
	denied(with_fields({"subnet_index": -1}), "subnet_index debe ser un entero")
	denied(with_fields({"subnet_index": 1.5}), "subnet_index debe ser un entero")
	denied(with_fields({"subnet_index": "3"}), "subnet_index debe ser un entero")
}

test_subnet_index_duplicate_rejected if {
	other := object.union(base, {"team": "ventas"})
	some m in denials([
		{"path": path, "contents": base},
		{"path": "stages/5-sandboxes/teams/ventas.yaml", "contents": other},
	])
	contains(m, "mismo subnet_index (0)")
}

test_distinct_subnet_indexes_allowed if {
	other := object.union(base, {"team": "ventas", "subnet_index": 1})
	count(denials([
		{"path": path, "contents": base},
		{"path": "stages/5-sandboxes/teams/ventas.yaml", "contents": other},
	])) == 0
}

test_gpu_l4_above_limit_rejected if denied(with_fields({"gpu_quota": {"nvidia-l4": 5}}), "gpu_quota.nvidia-l4 supera 4")

test_gpu_a100_above_limit_rejected if denied(with_fields({"gpu_quota": {"nvidia-a100": 2}}), "gpu_quota.nvidia-a100 supera 1")

test_gpu_above_limit_allowed_with_approval if {
	allowed(with_fields({"gpu_quota": {"nvidia-l4": 8, "nvidia-a100": 4}, "accelerator_approval": "REQ-1234"}))
}

test_blank_approval_does_not_count if {
	denied(with_fields({"gpu_quota": {"nvidia-l4": 8}, "accelerator_approval": "   "}), "sin accelerator_approval")
}

test_h100_requires_approval if {
	denied(with_fields({"gpu_quota": {"nvidia-h100": 1}}), "gpu_quota.nvidia-h100 requiere accelerator_approval")
	allowed(with_fields({"gpu_quota": {"nvidia-h100": 1}, "accelerator_approval": "REQ-1234"}))
}

test_tpu_requires_approval if {
	denied(with_fields({"gpu_quota": {"tpu": 8}}), "gpu_quota.tpu requiere accelerator_approval")
	allowed(with_fields({"gpu_quota": {"tpu": 8}, "accelerator_approval": "REQ-1234"}))
}

test_tpu_size_must_match_stage if {
	denied(with_fields({"gpu_quota": {"tpu": 2}, "accelerator_approval": "REQ-1234"}), "gpu_quota.tpu debe ser un tamaño de TPU v5e")
	allowed(with_fields({"gpu_quota": {"tpu": 256}, "accelerator_approval": "REQ-1234"}))
	allowed(with_fields({"gpu_quota": {"tpu": 0}}))
}

test_zero_h100_allowed_without_approval if allowed(with_fields({"gpu_quota": {"nvidia-h100": 0}}))

test_unknown_accelerator_rejected if denied(with_fields({"gpu_quota": {"nvidia-t4": 1}}), "acelerador desconocido en gpu_quota: nvidia-t4")

test_gpu_quota_values_must_be_integers if {
	denied(with_fields({"gpu_quota": {"nvidia-l4": -1}}), "gpu_quota.nvidia-l4 debe ser un entero")
	denied(with_fields({"gpu_quota": {"nvidia-l4": "2"}}), "gpu_quota.nvidia-l4 debe ser un entero")
}

test_gpu_quota_must_be_map if denied(with_fields({"gpu_quota": ["nvidia-l4"]}), "gpu_quota debe ser un mapa")

test_approval_must_be_text if denied(with_fields({"accelerator_approval": true}), "accelerator_approval debe ser texto")

test_all_valid_services_allowed if {
	allowed(with_fields({"allowed_services": ["workbench", "vertex-training", "vertex-endpoints", "vector-search", "gke-gpu", "agents"]}))
}

test_invalid_service_rejected if denied(with_fields({"allowed_services": ["workbench", "bigquery"]}), "servicio no permitido en allowed_services: bigquery")

test_lists_must_be_lists if {
	denied(with_fields({"allowed_services": "workbench"}), "allowed_services debe ser una lista")
	denied(with_fields({"data_access": "curated/ventas"}), "data_access debe ser una lista")
	denied(with_fields({"models": "gemini"}), "models debe ser una lista")
}

test_data_access_outside_curated_rejected if denied(with_fields({"data_access": ["landing/ventas"]}), "solo admite rutas curated/<carpeta>: landing/ventas")

test_data_access_bare_curated_rejected if {
	denied(with_fields({"data_access": ["curated/"]}), "curated/<carpeta>")
	denied(with_fields({"data_access": ["curated"]}), "curated/<carpeta>")
	denied(with_fields({"data_access": ["curated/ventas/"]}), "curated/<carpeta>")
}

test_data_access_nested_folder_allowed if allowed(with_fields({"data_access": ["curated/ventas/2026"]}))

test_sensitive_prefixes_empty_by_default if allowed(with_fields({"data_access": ["curated/clientes_anon"]}))

test_sensitive_data_requires_approval if {
	some m in main.deny with input as [{"path": path, "contents": base}]
		with time.now_ns as now
		with data.sensitive_prefixes as ["curated/clientes_anon"]
	contains(m, "curated/clientes_anon es sensible y requiere data_approval")
}

test_sensitive_subfolder_requires_approval if {
	c := object.union(base, {"data_access": ["curated/clientes_anon/2026"]})
	some m in main.deny with input as [{"path": path, "contents": c}]
		with time.now_ns as now
		with data.sensitive_prefixes as ["curated/clientes_anon/"]
	contains(m, "requiere data_approval")
}

test_similar_prefix_is_not_sensitive if {
	c := object.union(base, {"data_access": ["curated/clientes_anon_v2"]})
	count(main.deny) == 0 with input as [{"path": path, "contents": c}]
		with time.now_ns as now
		with data.sensitive_prefixes as ["curated/clientes_anon"]
}

test_sensitive_data_allowed_with_approval if {
	c := object.union(base, {"data_approval": "DATOS-77"})
	count(main.deny) == 0 with input as [{"path": path, "contents": c}]
		with time.now_ns as now
		with data.sensitive_prefixes as ["curated/clientes_anon"]
}

test_blank_data_approval_does_not_count if {
	c := object.union(base, {"data_approval": "  "})
	some m in main.deny with input as [{"path": path, "contents": c}]
		with time.now_ns as now
		with data.sensitive_prefixes as ["curated/clientes_anon"]
	contains(m, "requiere data_approval")
}

test_data_approval_must_be_text if denied(with_fields({"data_approval": 77}), "data_approval debe ser texto")

test_data_access_raw_rejected if {
	denied(with_fields({"data_access": ["raw/ventas"]}), "zona raw: raw/ventas")
	denied(with_fields({"data_access": ["curated/../raw/ventas"]}), "zona raw")
	denied(with_fields({"data_access": ["curated/RAW_clientes"]}), "zona raw")
}

test_allowed_models_pass if allowed(with_fields({"models": ["gemini", "gemma", "llama"]}))

test_model_outside_list_rejected if denied(with_fields({"models": ["gemini", "mistral"]}), "modelo fuera de la lista permitida: mistral")

test_groups_unknown_profile_rejected if denied(with_fields({"groups": {"admin": ["a@empresa.com"]}}), "perfil desconocido en groups: admin")

test_groups_must_be_emails if {
	denied(with_fields({"groups": {"revisor": ["revisores"]}}), "groups.revisor debe ser una lista de correos")
	denied(with_fields({"groups": {"revisor": "rev@empresa.com"}}), "groups.revisor debe ser una lista de correos")
}

test_groups_must_be_map if denied(with_fields({"groups": ["rev@empresa.com"]}), "groups debe ser un mapa")
