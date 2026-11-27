# observability

Tableros, alerta de GPU ociosa, SLO de la plataforma y vista de costos. `4-ai-platform` lo instancia una vez en `<prefijo>-ai-platform`. Los logs de auditoría centralizados ya los hace `1-org`.

Para que el tablero y la alerta vean las métricas de los sandboxes, cada proyecto `aisbx-<equipo>` debe estar en el alcance de métricas de `ai-platform` (`google_monitoring_monitored_project`, en `5-sandboxes`).

## Tablero

[`tablero.json`](tablero.json) tiene seis gráficas:

| Gráfica | Métrica |
|---|---|
| Uso de GPU en VM y Workbench por proyecto y modelo | `agent.googleapis.com/gpu/utilization` (Ops Agent) |
| Uso de GPU en GKE por proyecto y modelo | `kubernetes.io/container/accelerator/duty_cycle` |
| VM con GPU encendidas por proyecto | conteo de series de `agent.googleapis.com/gpu/utilization` |
| VM encendidas por proyecto, Workbench incluido | conteo de series de `compute.googleapis.com/instance/uptime` |
| Predicciones en endpoints de Vertex AI | `aiplatform.googleapis.com/prediction/online/prediction_count` |
| Tokens de Gemini por proyecto, modelo y tipo | `aiplatform.googleapis.com/publisher/online_serving/token_count` |

Las métricas de GPU de las VM solo existen si la VM tiene el Ops Agent (o el agente de DCGM).

## Alerta de GPU ociosa

Si una VM con GPU (Workbench incluido) pasa `minutos_inactividad` (60 por defecto) con su GPU más usada por debajo de `umbral_gpu_ociosa` (5 %), la alerta se abre y notifica a un canal de Pub/Sub que publica en el tópico de `cost-guard`, cuya función detiene la VM. Los `canales_adicionales` reciben la misma alerta, por ejemplo por correo. El módulo da `roles/pubsub.publisher` en el tópico al agente de notificaciones de Cloud Monitoring.

Los nodos de GKE no se apagan por esta alerta: sus node pools escalan a cero solos cuando no hay pods (módulo `gke-gpu`).

## SLO

Un servicio personalizado con un SLO de `objetivo_slo` (99.5 %) por mes calendario: la proporción de peticiones a la API de Vertex AI (`aiplatform.googleapis.com`) hechas desde el proyecto de plataforma que no terminan en error 5xx, medida con `serviceruntime.googleapis.com/api/request_count`. Es la parte compartida que usan todos los equipos y se mide sin agentes. Cloud Monitoring no permite limitar un SLO a horario laboral, así que se mide las 24 horas, lo que es más estricto que el PDF.

## Vista de costos

Crea el dataset `<nombre>_costos` (CMEK) con la vista `costo_por_equipo` sobre la exportación estándar de facturación del dataset de `1-org`. Agrupa por mes, equipo (etiqueta `team` del proyecto), proyecto, servicio, SKU, tipo de acelerador (`l4`, `a100`, `h100`, `tpu`...), modelo (Gemini, Gemma, Llama o Mistral, según el SKU) y moneda, con costo, créditos y costo neto. Es la fuente del tablero de costos en Looker Studio o en la consola de BigQuery.

La tabla la crea Google al activar la exportación y se llama `gcp_billing_export_v1_<cuenta con guiones bajos>`; `tabla_facturacion` permite usar otra (por ejemplo la detallada, `gcp_billing_export_resource_v1_...`). El dataset de costos debe estar en la misma región que el de facturación, y quien consulte la vista necesita leer el dataset de facturación (`1-org` ya se lo da al grupo de facturación).

BigQuery no deja crear una vista sobre una tabla que no existe, y la tabla de la exportación no existe hasta que alguien activa la exportación en la consola de Billing y Google escribe la primera vez (puede tardar unas horas). Por eso la vista solo se crea con `crear_vista_costos = true` (por defecto `false`); el dataset de costos sí se crea desde el principio. Pasos:

1. Activar la exportación estándar de facturación hacia el dataset `facturacion` de `1-org`.
2. Esperar a que aparezca la tabla `gcp_billing_export_v1_...` en ese dataset.
3. Volver a aplicar con `crear_vista_costos = true`. La cuenta que aplica necesita `roles/bigquery.dataViewer` en el dataset de facturación, y el proyecto de logging debe estar dentro del perímetro de VPC-SC (la vista está en `ai-platform`).

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto`, `numero_proyecto` | Proyecto de plataforma |
| `region` | Región del dataset de costos; por defecto `us-central1` |
| `nombre` | Prefijo de los recursos |
| `topico_cost_guard` | Salida `topico` de `cost-guard` |
| `canales_adicionales` | Otros canales para la alerta de GPU ociosa |
| `umbral_gpu_ociosa`, `minutos_inactividad` | 5 % y 60 minutos por defecto |
| `objetivo_slo` | 0.995 por defecto |
| `dataset_facturacion` | Salida `dataset_facturacion` de `1-org` |
| `billing_account`, `tabla_facturacion` | Para el nombre de la tabla exportada |
| `crear_vista_costos` | `true` cuando ya existe la tabla de la exportación; por defecto `false` |
| `llave_bigquery` | Llave CMEK del dataset de costos |
| `etiquetas` | Deben incluir `team`, `owner`, `cost_center`, `expires` y `managed_by` |

## Salidas

`tablero`, `alerta_gpu_ociosa`, `slo` y `vista_costos` (IDs; `vista_costos` es `null` mientras `crear_vista_costos` es `false`).

Las pruebas están en `tests/` y corren con `terraform test` usando proveedores simulados.
