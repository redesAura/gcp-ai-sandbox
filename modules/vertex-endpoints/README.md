# vertex-endpoints

Un endpoint privado de Vertex AI para servir modelos del sandbox. La fábrica de sandboxes (`5-sandboxes`) lo usa cuando el equipo tiene `vertex-endpoints` en `allowed_services`.

## Qué crea

- Un endpoint de Vertex AI con Private Service Connect: no tiene acceso público ni peering, y solo se llega a él desde los proyectos de `project_allowlist` (el del sandbox más `proyectos_permitidos`).
- CMEK con la llave de aiplatform.
- Registro de peticiones y respuestas en BigQuery (`tabla_registro`, `bq://proyecto.dataset.tabla`) con `tasa_muestreo` de 1.0 por defecto. El dataset es el del sandbox en `5-sandboxes` (o, para endpoints de la plataforma, `prefijo_tabla_registro` de `ai-guardrails`), con la retención de 90 días; la tabla no debe existir, Vertex la crea. Solo se registran `predict` y `rawPredict`.
- El ID del endpoint tiene que ser numérico; si no se pasa `id_endpoint` se calcula a partir del proyecto, la región y el nombre, así que no cambia entre planes.
- Cuando se pasa `adjunto_servicio`, el lado consumidor: una IP interna en la subred del equipo y una regla de reenvío de PSC hacia el endpoint.

## Cómo se usa

Desplegar un modelo no es un recurso de Terraform; el equipo lo hace con el SDK. Por ejemplo, Gemma 3 de Model Garden (la política de `vertex-models` debe permitir `publishers/google/models/gemma3:deploy`). La imagen de serving y la ruta de los pesos salen de la ficha del modelo en Model Garden:

```python
from google.cloud import aiplatform

aiplatform.init(project="redesaura-aisbx-analitica", location="us-central1",
                encryption_spec_key_name="<llave aiplatform>")

modelo = aiplatform.Model.upload(
    display_name="gemma3-1b",
    serving_container_image_uri="<imagen vLLM de la ficha>",
    artifact_uri="<ruta gs:// de los pesos>",
)

endpoint = aiplatform.PrivateEndpoint("<salida nombre>")
endpoint.deploy(model=modelo, machine_type="g2-standard-12",
                accelerator_type="NVIDIA_L4", accelerator_count=1,
                min_replica_count=1, max_replica_count=1)
```

Con el modelo desplegado, el service attachment aparece en `gcloud ai endpoints describe <id> --region=us-central1` (`deployedModels[].privateEndpoints.serviceAttachment`). Ese valor va en `adjunto_servicio` (en `5-sandboxes`, plataforma lo pone en `adjuntos_psc_endpoints` de su tfvars) y el siguiente apply crea la IP de PSC (`ip_psc`). Desde la subred del equipo:

```bash
curl -X POST -H "Authorization: Bearer $(gcloud auth print-access-token)" \
  -H "Content-Type: application/json" \
  http://<ip_psc>/v1/projects/redesaura-aisbx-analitica/locations/us-central1/endpoints/<id>:predict \
  -d @peticion.json
```

### Fuera de horario

Los endpoints no escalan a cero con la configuración GA: un modelo desplegado mantiene al menos una réplica. Hay dos formas de no pagar GPU fuera de horario:

- Desplegar con escalado a cero (vista previa, API `v1beta1`): `minReplicaCount: 0` y `scaleToZeroSpec` en el `deployModel`. La réplica se apaga tras el tiempo sin tráfico y vuelve con la primera petición.
- Quitar el modelo al final del día (`gcloud ai endpoints undeploy-model`) y volver a desplegarlo en la mañana. El presupuesto del sandbox hace lo mismo al llegar al 100 %.

### Riesgos conocidos

- **PSC tras quitar el modelo.** Si el endpoint pasa más de unos 10 minutos sin modelo desplegado, Google puede borrar el service attachment y la regla de reenvío del lado consumidor queda en `CLOSED`. Después de un undeploy nocturno o de un apagado por presupuesto, al volver a desplegar hay que leer el service attachment nuevo y volver a pasarlo en `adjunto_servicio` (`adjuntos_psc_endpoints` en `5-sandboxes`; el apply recrea la regla de PSC).
- **`proyectos_permitidos` recrea el endpoint.** Cambiar la lista de proyectos de PSC destruye el endpoint y lo crea de nuevo, con los modelos desplegados y el attachment incluidos.
- **Modelos de Model Garden dentro del perímetro.** Desplegar un modelo abierto de Model Garden puede necesitar leer los buckets de artefactos de modelos de Google, que están fuera del perímetro de VPC-SC, y entonces haría falta una regla de egreso. Hay que comprobarlo con el modelo de la demo antes de la demo.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto del sandbox |
| `region` | `us-central1` por defecto |
| `nombre` | Nombre visible del endpoint y prefijo de la IP y la regla de PSC |
| `id_endpoint` | ID numérico; null lo calcula |
| `proyectos_permitidos` | Proyectos extra que pueden conectarse por PSC |
| `llave_aiplatform` | ID de la llave CMEK de aiplatform |
| `tabla_registro` | `bq://proyecto.dataset.tabla` |
| `tasa_muestreo` | Mayor que 0 y hasta 1; 1.0 por defecto |
| `adjunto_servicio` | Service attachment del endpoint, después del primer despliegue |
| `red`, `subred` | VPC y subred compartidas; obligatorias con `adjunto_servicio` |
| `etiquetas` | Deben incluir team, owner, cost_center, expires y managed_by |

## Salidas

`id`, `nombre` (ID numérico) e `ip_psc` (null hasta que se crea).

## Requisitos fuera del módulo

- El agente de Vertex AI del proyecto necesita `cryptoKeyEncrypterDecrypter` sobre la llave de aiplatform y permiso para crear la tabla en el dataset de registro (`bigquery.dataEditor` sobre ese dataset).
- El proyecto del sandbox necesita `compute.networkUser` sobre la subred del equipo para la IP de PSC.
