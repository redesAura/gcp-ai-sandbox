locals {
  carpeta_equipos = "${path.module}/${var.directorio_equipos}"

  # Nombre del archivo sin .yaml => contenido
  archivos = {
    for f in fileset(local.carpeta_equipos, "*.yaml") : trimsuffix(f, ".yaml") => yamldecode(file("${local.carpeta_equipos}/${f}"))
  }

  # Los campos se normalizan para que un archivo mal formado falle en las validaciones de abajo y no en
  # medio de un recurso. yamldecode convierte las fechas en "AAAA-MM-DDT00:00:00Z"
  equipos = {
    for nombre, a in local.archivos : nombre => {
      team                 = try(tostring(a.team), null)
      owner_group          = try(tostring(a.owner_group), null)
      expires              = try(substr(tostring(a.expires), 0, 10), null)
      monthly_budget_usd   = try(tonumber(a.monthly_budget_usd), var.default_sandbox_budget_usd)
      subnet_index         = try(tonumber(a.subnet_index), null)
      gpu_quota            = try({ for k, v in a.gpu_quota : k => tonumber(v) }, {})
      accelerator_approval = try(coalesce(tostring(a.accelerator_approval), ""), "")
      allowed_services     = try([for s in a.allowed_services : tostring(s)], [])
      data_access          = try([for d in a.data_access : tostring(d)], [])
      data_approval        = try(coalesce(tostring(a.data_approval), ""), "")
      groups               = try({ for p, g in a.groups : p => [for x in g : tostring(x)] }, {})
      faltantes            = [for c in ["team", "owner_group", "expires", "subnet_index"] : c if try(a[c], null) == null]
    }
  }

  fecha_valida = { for n, e in local.equipos : n => can(regex("^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$", e.expires)) }

  indice_valido = {
    for n, e in local.equipos : n => try(e.subnet_index >= 0 && e.subnet_index <= 31 && floor(e.subnet_index) == e.subnet_index, false)
  }

  # Una cuota de TPU solo crea la VM si viene con aprobación
  con_tpu = { for n, e in local.equipos : n => lookup(e.gpu_quota, "tpu", 0) > 0 && e.accelerator_approval != "" }

  # Igual a tpu_sizes de policies/data.yaml
  tamanos_tpu = [1, 4, 8, 16, 32, 64, 128, 256]

  servicios_validos = ["workbench", "vertex-training", "vertex-endpoints", "vector-search", "gke-gpu", "agents"]
}

# Las políticas de policies/ ya revisan los archivos en el PR; esto evita aplicar uno que se las saltó
resource "terraform_data" "archivo_equipo" {
  for_each = local.equipos

  input = each.value.expires

  lifecycle {
    precondition {
      condition     = length(each.value.faltantes) == 0
      error_message = "teams/${each.key}.yaml: faltan campos obligatorios: ${join(", ", each.value.faltantes)}."
    }

    precondition {
      condition     = each.value.team == each.key && can(regex("^[a-z][a-z0-9-]{0,11}[a-z0-9]$", each.key))
      error_message = "teams/${each.key}.yaml: team debe ser igual al nombre del archivo, tener de 2 a 13 caracteres [a-z0-9-], empezar con letra y no terminar en guion."
    }

    precondition {
      condition     = can(regex("^[a-z0-9._%+-]+@[a-z0-9.-]+\\.[a-z]{2,}$", each.value.owner_group))
      error_message = "teams/${each.key}.yaml: owner_group debe ser un correo en minúsculas."
    }

    precondition {
      condition     = local.fecha_valida[each.key]
      error_message = "teams/${each.key}.yaml: expires debe ser una fecha AAAA-MM-DD."
    }

    precondition {
      condition     = each.value.monthly_budget_usd > 0 && floor(each.value.monthly_budget_usd) == each.value.monthly_budget_usd
      error_message = "teams/${each.key}.yaml: monthly_budget_usd debe ser un entero mayor que 0."
    }

    precondition {
      condition     = local.indice_valido[each.key]
      error_message = "teams/${each.key}.yaml: subnet_index debe ser un entero de 0 a 31."
    }

    precondition {
      condition     = length([for n, e in local.equipos : n if e.subnet_index == each.value.subnet_index]) == 1
      error_message = "teams/${each.key}.yaml: subnet_index ${try(tostring(each.value.subnet_index), "")} ya lo usa otro equipo."
    }

    precondition {
      condition     = alltrue([for s in each.value.allowed_services : contains(local.servicios_validos, s)])
      error_message = "teams/${each.key}.yaml: allowed_services solo admite ${join(", ", local.servicios_validos)}."
    }

    precondition {
      condition     = alltrue([for d in each.value.data_access : can(regex("^curated/[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*$", d))])
      error_message = "teams/${each.key}.yaml: data_access solo admite rutas curated/<carpeta>."
    }

    precondition {
      condition     = alltrue([for p in keys(each.value.groups) : contains(["cientifico_datos", "ingeniero_ml", "revisor"], p)])
      error_message = "teams/${each.key}.yaml: los perfiles de groups son cientifico_datos, ingeniero_ml y revisor."
    }

    precondition {
      condition     = lookup(each.value.gpu_quota, "tpu", 0) == 0 || contains(local.tamanos_tpu, lookup(each.value.gpu_quota, "tpu", 0))
      error_message = "teams/${each.key}.yaml: la cuota de TPU debe ser un tamaño de v5e: 1, 4, 8, 16, 32, 64, 128 o 256."
    }
  }
}
