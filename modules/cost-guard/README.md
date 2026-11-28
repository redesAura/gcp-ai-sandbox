# cost-guard

Hace que ningún sandbox gaste más que su presupuesto. Tiene dos partes:

- Este módulo, que `4-ai-platform` instancia una vez en `<prefijo>-ai-platform`: un tópico de Pub/Sub para los avisos y una función de Cloud Run (Python 3.12) que se dispara con cada mensaje del tópico.
- El submódulo [`presupuesto`](presupuesto/), que `5-sandboxes` llama una vez por equipo: crea el presupuesto mensual del proyecto con avisos al 50, 80 y 100 % que publican en el tópico.

## Qué hace la función

El código está en [`funcion/`](funcion/). Lee dos tipos de mensaje:

- **Aviso de presupuesto** (Cloud Billing, esquema 1.0). Si `costAmount / budgetAmount` es menor que 1 no hace nada. Al llegar al 100 % toma el ID del proyecto del final del nombre visible del presupuesto y en ese proyecto: detiene las VM con GPU (salvo nodos de GKE), detiene las instancias de Workbench, apaga el autoescalado de los node pools con GPU y los deja en cero nodos, retira todos los modelos desplegados en los endpoints de Vertex AI, cancela los custom jobs, ajustes de hiperparámetros y pipelines de Vertex AI que siguen en curso, y detiene las TPU VM encendidas (API de TPU v2, en las zonas de esas regiones). Todo lo de Vertex AI y TPU se busca en `regiones_vertex`.
- **Alerta de GPU ociosa** (canal de Pub/Sub de Cloud Monitoring, del módulo `observability`). Si el incidente está abierto y es de una VM (`gce_instance`), la detiene.

Cualquier otro mensaje se registra y se ignora. La función solo actúa sobre proyectos cuyo ID empieza con `prefijo_sandbox` (`<prefijo>-aisbx-`): un mensaje que nombre otro proyecto, como `ai-platform`, se ignora aunque alguien con permiso de publicar lo falsifique. Además, sus permisos de apagado se dan solo en la carpeta `equipos` (lo hace `1-org`). Es idempotente: solo actúa sobre lo que sigue encendido o en curso, así que los avisos repetidos no hacen nada nuevo. Un paso que falla no impide los demás, y todo queda en Cloud Logging como JSON. Los avisos al 50 y 80 % llegan por correo a los administradores de facturación (y a `canales_notificacion` del presupuesto).

La función no recibe tráfico de Internet (`ALLOW_INTERNAL_ONLY`) y solo su propia cuenta, que usa el disparador de Eventarc, tiene `roles/run.invoker`.

## CMEK

El tópico usa `llave_pubsub`, el bucket con el zip del código usa `llave_storage`, y la función y el repositorio de Artifact Registry donde se compila su imagen usan `llave_artifactregistry`. El repositorio es propio porque `ai-sandbox` exige CMEK en Artifact Registry y el repositorio automático `gcf-artifacts` no lo tiene. La compilación usa una cuenta propia con permisos solo sobre ese bucket, ese repositorio y los logs.

## Permisos de la función

El módulo no da roles fuera de su proyecto. Los permisos de apagado son el rol personalizado de organización `apagadoCostGuard`, que `1-org` crea y asigna a `cuenta_funcion` en la carpeta `ai-sandbox/equipos` en su segunda pasada (con `cuenta_cost_guard`, después de aplicar `4-ai-platform`). No hay roles predefinidos ni permisos en `ai-sandbox`: un aviso falso nunca puede apagar `ai-platform` ni `ai-data`. El rol solo lista, lee, detiene y cancela:

| Permisos | Para |
|---|---|
| `compute.instances.list/get/stop`, `compute.zoneOperations.get` | Detener VM con GPU |
| `tpu.locations.list`, `tpu.nodes.list/get/stop`, `tpu.operations.get` | Detener TPU VM |
| `notebooks.instances.list/get/stop` | Detener instancias de Workbench |
| `container.clusters.list/get/update`, `container.operations.get` | Cambiar autoescalado y tamaño de node pools |
| `aiplatform.endpoints.list/get/undeploy` | Retirar modelos de los endpoints |
| `aiplatform.customJobs.list/cancel`, `aiplatform.hyperparameterTuningJobs.list/cancel`, `aiplatform.pipelineJobs.list/cancel` | Cancelar entrenamientos y pipelines |
| `resourcemanager.projects.get` | Leer el proyecto |

Sin la segunda pasada de `1-org` la función recibe los avisos pero no puede apagar nada.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto del tópico y la función |
| `region` | `us-central1` (por defecto) o `us-east4` |
| `nombre` | Prefijo de los recursos, como `redesaura-cost-guard` |
| `llave_pubsub`, `llave_storage`, `llave_artifactregistry` | IDs de las llaves CMEK |
| `regiones_vertex` | Regiones donde buscar endpoints, trabajos de Vertex AI y TPU VM; por defecto `us-central1` y `us-east4` |
| `prefijo_sandbox` | Prefijo de los proyectos de sandbox (`<prefijo>-aisbx-`); la función ignora cualquier otro |
| `etiquetas` | Deben incluir `team`, `owner`, `cost_center`, `expires` y `managed_by` |

## Salidas

| Salida | Descripción |
|---|---|
| `topico` | ID del tópico, para los presupuestos y el canal de alertas |
| `funcion` | ID de la función |
| `cuenta_funcion` | Correo de la cuenta de la función |

## Pruebas

`terraform test` usa proveedores simulados (también `archive`). La lógica de la función tiene pruebas con pytest y clientes simulados, sin red:

```sh
python3 -m venv /tmp/venv-cost-guard
/tmp/venv-cost-guard/bin/pip install -r funcion/requirements.txt pytest
cd funcion && /tmp/venv-cost-guard/bin/python -m pytest
```
