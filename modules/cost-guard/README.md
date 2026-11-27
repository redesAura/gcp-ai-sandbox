# cost-guard

Hace que ningún sandbox gaste más que su presupuesto. Tiene dos partes:

- Este módulo, que `4-ai-platform` instancia una vez en `<prefijo>-ai-platform`: un tópico de Pub/Sub para los avisos y una función de Cloud Run (Python 3.12) que se dispara con cada mensaje del tópico.
- El submódulo [`presupuesto`](presupuesto/), que `5-sandboxes` llama una vez por equipo: crea el presupuesto mensual del proyecto con avisos al 50, 80 y 100 % que publican en el tópico.

## Qué hace la función

El código está en [`funcion/`](funcion/). Lee dos tipos de mensaje:

- **Aviso de presupuesto** (Cloud Billing, esquema 1.0). Si `costAmount / budgetAmount` es menor que 1 no hace nada. Al llegar al 100 % toma el ID del proyecto del final del nombre visible del presupuesto y en ese proyecto: detiene las VM con GPU (salvo nodos de GKE), detiene las instancias de Workbench, apaga el autoescalado de los node pools con GPU y los deja en cero nodos, y retira todos los modelos desplegados en los endpoints de Vertex AI de `regiones_vertex`.
- **Alerta de GPU ociosa** (canal de Pub/Sub de Cloud Monitoring, del módulo `observability`). Si el incidente está abierto y es de una VM (`gce_instance`), la detiene.

Cualquier otro mensaje se registra y se ignora. La función solo actúa sobre proyectos cuyo ID empieza con `prefijo_sandbox` (`<prefijo>-aisbx-`): un mensaje que nombre otro proyecto, como `ai-platform`, se ignora aunque alguien con permiso de publicar lo falsifique. Además, sus permisos de apagado se dan solo en la carpeta `equipos` (lo hace `1-org`). Es idempotente: solo actúa sobre lo que sigue encendido, así que los avisos repetidos no hacen nada nuevo. Un paso que falla no impide los demás, y todo queda en Cloud Logging como JSON. Los avisos al 50 y 80 % llegan por correo a los administradores de facturación (y a `canales_notificacion` del presupuesto).

La función no recibe tráfico de Internet (`ALLOW_INTERNAL_ONLY`) y solo su propia cuenta, que usa el disparador de Eventarc, tiene `roles/run.invoker`.

## CMEK

El tópico usa `llave_pubsub`, el bucket con el zip del código usa `llave_storage`, y la función y el repositorio de Artifact Registry donde se compila su imagen usan `llave_artifactregistry`. El repositorio es propio porque `ai-sandbox` exige CMEK en Artifact Registry y el repositorio automático `gcf-artifacts` no lo tiene. La compilación usa una cuenta propia con permisos solo sobre ese bucket, ese repositorio y los logs.

## Permisos de la función

El módulo no da roles fuera de su proyecto. La etapa debe dar a `cuenta_funcion` los roles de `roles_carpeta` en la carpeta `ai-sandbox`:

| Rol | Para |
|---|---|
| `roles/compute.instanceAdmin.v1` | Listar y detener VM |
| `roles/notebooks.admin` | Detener instancias de Workbench |
| `roles/container.clusterAdmin` | Cambiar autoescalado y tamaño de node pools |
| `roles/aiplatform.user` | Retirar modelos de los endpoints |

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto del tópico y la función |
| `region` | `us-central1` (por defecto) o `us-east4` |
| `nombre` | Prefijo de los recursos, como `redesaura-cost-guard` |
| `llave_pubsub`, `llave_storage`, `llave_artifactregistry` | IDs de las llaves CMEK |
| `regiones_vertex` | Regiones donde buscar endpoints; por defecto `us-central1` y `us-east4` |
| `etiquetas` | Deben incluir `team`, `owner`, `cost_center`, `expires` y `managed_by` |

## Salidas

| Salida | Descripción |
|---|---|
| `topico` | ID del tópico, para los presupuestos y el canal de alertas |
| `funcion` | ID de la función |
| `cuenta_funcion` | Correo de la cuenta de la función |
| `roles_carpeta` | Roles que necesita en la carpeta `ai-sandbox` |

## Pruebas

`terraform test` usa proveedores simulados (también `archive`). La lógica de la función tiene pruebas con pytest y clientes simulados, sin red:

```sh
python3 -m venv /tmp/venv-cost-guard
/tmp/venv-cost-guard/bin/pip install -r funcion/requirements.txt pytest
cd funcion && /tmp/venv-cost-guard/bin/python -m pytest
```
