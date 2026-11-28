# Política de archivos de equipo (stages/5-sandboxes/teams/*.yaml).
# Se ejecuta con `conftest test --combine`: input es una lista de { path, contents }.
# La fecha de expiración se compara con time.now_ns(), es decir, con el reloj del momento
# en que corre el pipeline. Si se pasa data.changed_team_files (lo hace el CI), esa revisión
# solo aplica a los archivos del PR, para que un sandbox vencido que espera su borrado no
# bloquee los PR de otros equipos.
package main

import rego.v1

required_keys := ["team", "owner_group", "expires", "monthly_budget_usd", "subnet_index"]

teams := [f | some f in input; is_object(f.contents)]

file_team(path) := trim_suffix(base, ".yaml") if {
	parts := split(path, "/")
	base := parts[count(parts) - 1]
}

present(c, key) if object.get(c, key, null) != null

valid_email(s) if {
	is_string(s)
	regex.match(`^[^@\s]+@[^@\s]+\.[^@\s]+$`, s)
}

# Mismo formato que acepta 5-sandboxes: minúsculas, para la etiqueta owner del proyecto
valid_owner_group(s) if {
	is_string(s)
	regex.match(`^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$`, s)
}

valid_date(e) if {
	is_string(e)
	regex.match(`^\d{4}-\d{2}-\d{2}`, e)
	time.parse_ns("2006-01-02", substring(e, 0, 10))
}

expiry_checked(_) if not data.changed_team_files

expiry_checked(path) if path in data.changed_team_files

date_ns(e) := time.parse_ns("2006-01-02", substring(e, 0, 10))

non_negative_int(n) if {
	is_number(n)
	n >= 0
	n == round(n)
}

valid_budget(b) if {
	is_number(b)
	b > 0
	b == round(b)
}

approved(c) if {
	is_string(c.accelerator_approval)
	trim_space(c.accelerator_approval) != ""
}

deny contains msg if {
	some f in input
	not is_object(f.contents)
	msg := sprintf("%s: el archivo debe ser un mapa YAML", [f.path])
}

deny contains msg if {
	some f in input
	not endswith(f.path, ".yaml")
	msg := sprintf("%s: los archivos de equipo usan la extensión .yaml (5-sandboxes no lee .yml)", [f.path])
}

deny contains msg if {
	some f in teams
	some key in required_keys
	not present(f.contents, key)
	msg := sprintf("%s: falta el campo obligatorio %s", [f.path, key])
}

deny contains msg if {
	some f in teams
	some key in object.keys(f.contents)
	not key in data.valid_keys
	msg := sprintf("%s: campo desconocido %s", [f.path, key])
}

deny contains msg if {
	some f in teams
	present(f.contents, "team")
	not regex.match(`^[a-z][a-z0-9-]{0,11}[a-z0-9]$`, sprintf("%v", [f.contents.team]))
	msg := sprintf("%s: team debe tener de 2 a 13 caracteres [a-z0-9-], empezar con letra y no terminar en guion", [f.path])
}

deny contains msg if {
	some f in teams
	present(f.contents, "team")
	sprintf("%v", [f.contents.team]) != file_team(f.path)
	msg := sprintf("%s: team (%v) debe coincidir con el nombre del archivo", [f.path, f.contents.team])
}

deny contains msg if {
	some f in teams
	present(f.contents, "owner_group")
	not valid_owner_group(f.contents.owner_group)
	msg := sprintf("%s: owner_group debe ser un correo de grupo en minúsculas", [f.path])
}

deny contains msg if {
	some f in teams
	present(f.contents, "expires")
	not valid_date(f.contents.expires)
	msg := sprintf("%s: expires debe ser una fecha AAAA-MM-DD", [f.path])
}

deny contains msg if {
	some f in teams
	valid_date(f.contents.expires)
	expiry_checked(f.path)
	date_ns(f.contents.expires) <= time.now_ns()
	msg := sprintf("%s: expires (%s) debe ser una fecha futura", [f.path, f.contents.expires])
}

deny contains msg if {
	some f in teams
	present(f.contents, "monthly_budget_usd")
	not valid_budget(f.contents.monthly_budget_usd)
	msg := sprintf("%s: monthly_budget_usd debe ser un entero mayor que 0", [f.path])
}

deny contains msg if {
	some f in teams
	valid_budget(f.contents.monthly_budget_usd)
	f.contents.monthly_budget_usd > data.max_monthly_budget_usd
	msg := sprintf("%s: monthly_budget_usd supera el máximo de %v USD", [f.path, data.max_monthly_budget_usd])
}

deny contains msg if {
	some f in teams
	present(f.contents, "subnet_index")
	i := f.contents.subnet_index
	not subnet_in_range(i)
	msg := sprintf("%s: subnet_index debe ser un entero de 0 a %v", [f.path, data.max_subnet_index])
}

subnet_in_range(i) if {
	non_negative_int(i)
	i <= data.max_subnet_index
}

deny contains msg if {
	some a, f in teams
	some b, g in teams
	a < b
	present(f.contents, "subnet_index")
	f.contents.subnet_index == g.contents.subnet_index
	msg := sprintf("%s y %s usan el mismo subnet_index (%v)", [f.path, g.path, f.contents.subnet_index])
}

known_accelerators := object.keys(data.gpu_limits_without_approval) | {k | some k in data.accelerators_requiring_approval}

deny contains msg if {
	some f in teams
	present(f.contents, "gpu_quota")
	not is_object(f.contents.gpu_quota)
	msg := sprintf("%s: gpu_quota debe ser un mapa acelerador => cantidad", [f.path])
}

deny contains msg if {
	some f in teams
	some k, _ in f.contents.gpu_quota
	not k in known_accelerators
	msg := sprintf("%s: acelerador desconocido en gpu_quota: %s", [f.path, k])
}

deny contains msg if {
	some f in teams
	some k, v in f.contents.gpu_quota
	not non_negative_int(v)
	msg := sprintf("%s: gpu_quota.%s debe ser un entero mayor o igual a 0", [f.path, k])
}

deny contains msg if {
	some f in teams
	some k, v in f.contents.gpu_quota
	v > data.gpu_limits_without_approval[k]
	not approved(f.contents)
	msg := sprintf("%s: gpu_quota.%s supera %v sin accelerator_approval", [f.path, k, data.gpu_limits_without_approval[k]])
}

deny contains msg if {
	some f in teams
	some k in data.accelerators_requiring_approval
	f.contents.gpu_quota[k] > 0
	not approved(f.contents)
	msg := sprintf("%s: gpu_quota.%s requiere accelerator_approval", [f.path, k])
}

deny contains msg if {
	some f in teams
	v := f.contents.gpu_quota.tpu
	non_negative_int(v)
	v > 0
	not v in data.tpu_sizes
	msg := sprintf("%s: gpu_quota.tpu debe ser un tamaño de TPU v5e: %v", [f.path, concat(", ", [sprintf("%v", [t]) | some t in data.tpu_sizes])])
}

deny contains msg if {
	some f in teams
	present(f.contents, "accelerator_approval")
	not is_string(f.contents.accelerator_approval)
	msg := sprintf("%s: accelerator_approval debe ser texto (ticket o referencia de aprobación)", [f.path])
}

deny contains msg if {
	some f in teams
	some key in ["allowed_services", "data_access", "models"]
	present(f.contents, key)
	not is_array(f.contents[key])
	msg := sprintf("%s: %s debe ser una lista", [f.path, key])
}

deny contains msg if {
	some f in teams
	some s in f.contents.allowed_services
	not s in data.valid_services
	msg := sprintf("%s: servicio no permitido en allowed_services: %v", [f.path, s])
}

deny contains msg if {
	some f in teams
	some d in f.contents.data_access
	not valid_data_path(d)
	msg := sprintf("%s: data_access solo admite rutas curated/<carpeta>: %v", [f.path, d])
}

# Mismo formato que acepta 5-sandboxes
valid_data_path(d) if {
	is_string(d)
	regex.match(`^curated/[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*$`, d)
}

sensitive(d) if {
	some p in data.sensitive_prefixes
	prefix := trim_suffix(p, "/")
	d == prefix
}

sensitive(d) if {
	some p in data.sensitive_prefixes
	startswith(d, concat("", [trim_suffix(p, "/"), "/"]))
}

data_approved(c) if {
	is_string(c.data_approval)
	trim_space(c.data_approval) != ""
}

deny contains msg if {
	some f in teams
	some d in f.contents.data_access
	is_string(d)
	sensitive(d)
	not data_approved(f.contents)
	msg := sprintf("%s: data_access %v es sensible y requiere data_approval", [f.path, d])
}

deny contains msg if {
	some f in teams
	present(f.contents, "data_approval")
	not is_string(f.contents.data_approval)
	msg := sprintf("%s: data_approval debe ser texto (referencia de la aprobación del dueño de los datos)", [f.path])
}

deny contains msg if {
	some f in teams
	some d in f.contents.data_access
	contains(lower(sprintf("%v", [d])), "raw")
	msg := sprintf("%s: data_access no puede incluir la zona raw: %v", [f.path, d])
}

deny contains msg if {
	some f in teams
	some m in f.contents.models
	not m in data.allowed_models
	msg := sprintf("%s: modelo fuera de la lista permitida: %v", [f.path, m])
}

deny contains msg if {
	some f in teams
	present(f.contents, "groups")
	not is_object(f.contents.groups)
	msg := sprintf("%s: groups debe ser un mapa perfil => lista de grupos", [f.path])
}

deny contains msg if {
	some f in teams
	some p, _ in f.contents.groups
	not p in data.valid_profiles
	msg := sprintf("%s: perfil desconocido en groups: %s", [f.path, p])
}

deny contains msg if {
	some f in teams
	some p, gs in f.contents.groups
	not valid_group_list(gs)
	msg := sprintf("%s: groups.%s debe ser una lista de correos de grupo", [f.path, p])
}

valid_group_list(gs) if {
	is_array(gs)
	every g in gs {
		valid_email(g)
	}
}
