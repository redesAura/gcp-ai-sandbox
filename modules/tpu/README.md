# tpu

Una VM de TPU (`google_tpu_v2_vm`, que solo existe en `google-beta`). Las TPU se dan solo por solicitud: `4-ai-platform` no crea ninguna, y la fábrica de sandboxes usa este módulo cuando un equipo tiene `accelerator_approval` y cuota de TPU aprobada.

## Qué crea

- La VM de TPU en la subred del equipo, sin IP externa (`enable_external_ips = false`), igual que exige la política de organización.
- Capacidad Spot por defecto.
- OS Login activado por metadatos y la cuenta de servicio que se le pase, con el scope `cloud-platform` (los permisos reales los da IAM).

El recurso no permite CMEK en el disco de arranque de la TPU, así que ese disco queda con cifrado de Google. Los datos de entrenamiento deben leerse de buckets con CMEK en lugar de guardarse en la VM.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto del sandbox |
| `nombre` | Nombre de la VM de TPU |
| `zona` | Zona con cuota aprobada, por ejemplo `us-central1-a` |
| `tipo_acelerador` | Tipo y tamaño, por ejemplo `v5litepod-8` |
| `version_runtime` | Versión de software; para v5e es `v2-alpha-tpuv5-lite` |
| `red`, `subred` | VPC y subred compartidas |
| `spot` | `true` por defecto |
| `cuenta_servicio` | Correo de la cuenta de servicio |
| `etiquetas` | Deben incluir team, owner, cost_center, expires y managed_by |

## Salidas

`id` y `nombre`.
