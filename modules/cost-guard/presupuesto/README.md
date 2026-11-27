# cost-guard/presupuesto

Presupuesto mensual de un sandbox (`google_billing_budget`). Cuenta solo el gasto del proyecto, en dólares y con créditos incluidos, y en cada umbral (por defecto 50, 80 y 100 %) publica en el tópico de `cost-guard` y avisa por correo a los administradores de facturación. Al 100 % la función de `cost-guard` apaga GPU, Workbench y endpoints del proyecto.

Los avisos de Cloud Billing no traen el proyecto, así que la función lo lee del final del nombre visible: por eso `nombre_visible` debe terminar con el ID del proyecto (por defecto, `presupuesto <proyecto>`).

## Entradas

| Variable | Descripción |
|---|---|
| `billing_account` | `XXXXXX-XXXXXX-XXXXXX` |
| `proyecto` | ID del proyecto del sandbox |
| `numero_proyecto` | Número del proyecto, para el filtro |
| `monto_usd` | Presupuesto mensual, entero mayor que 0 |
| `umbrales` | Fracciones con aviso; por defecto `[0.5, 0.8, 1.0]`, debe incluir `1.0` |
| `topico` | Salida `topico` de `cost-guard` |
| `nombre_visible` | Opcional; hasta 60 caracteres y termina con el ID del proyecto |
| `canales_notificacion` | Opcional; hasta 5 canales de Cloud Monitoring con copia de los avisos |

## Salidas

`id` del presupuesto y `nombre_visible`.

## Ejemplo

```hcl
module "presupuesto" {
  source   = "../../modules/cost-guard/presupuesto"
  for_each = local.equipos

  billing_account = var.billing_account
  proyecto        = module.sandbox[each.key].project_id
  numero_proyecto = module.sandbox[each.key].numero
  monto_usd       = each.value.monthly_budget_usd
  topico          = var.cost_guard.topico
}
```
