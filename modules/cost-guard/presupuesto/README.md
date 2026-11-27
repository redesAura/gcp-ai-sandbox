# cost-guard/presupuesto

Presupuesto mensual de un sandbox (`google_billing_budget`). Cuenta solo el gasto del proyecto, con créditos incluidos, y en cada umbral (por defecto 50, 80 y 100 %) publica en el tópico de `cost-guard` y avisa por correo a los administradores de facturación. Al 100 % la función de `cost-guard` apaga GPU, TPU, Workbench, endpoints y trabajos de Vertex AI del proyecto.

El monto (`monto_usd`) está en la moneda de la cuenta de facturación: la API de presupuestos solo acepta esa moneda, así que `moneda` se deja en `null` y solo se fija si se quiere que el apply falle cuando la cuenta use otra. La variable se sigue llamando `monto_usd` para no romper a `5-sandboxes`, que le pasa `monthly_budget_usd`; con una cuenta en dólares coinciden.

Los avisos de Cloud Billing no traen el proyecto, así que la función lo lee del final del nombre visible: por eso `nombre_visible` debe terminar con el ID del proyecto (por defecto, `presupuesto <proyecto>`).

## Entradas

| Variable | Descripción |
|---|---|
| `billing_account` | `XXXXXX-XXXXXX-XXXXXX` |
| `proyecto` | ID del proyecto del sandbox |
| `numero_proyecto` | Número del proyecto, para el filtro |
| `monto_usd` | Presupuesto mensual en la moneda de la cuenta de facturación, entero mayor que 0 |
| `moneda` | Opcional; código ISO 4217. `null` (por defecto) usa la moneda de la cuenta |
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
