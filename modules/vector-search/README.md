# vector-search

Un índice de Vertex AI Vector Search por equipo, para RAG y búsqueda semántica. Hoy no se instancia: el proveedor 6.50 no permite ponerle CMEK al índice ni al index endpoint, y la política de CMEK obligatorio de `ai-sandbox` rechaza crearlos sin llave. Mientras tanto el equipo los crea por la API de Vertex AI (ver [CMEK](#cmek)); el código queda para cuando el proveedor soporte la llave.

## Qué crea

- Un índice tree-AH con actualizaciones en streaming: nace vacío y el equipo lo llena con `upsertDatapoints`, sin cargar archivos. 768 dimensiones por defecto (las de `text-embedding-005`), producto punto con vectores normalizados (equivale a coseno) y shards `SMALL`.
- Un index endpoint con Private Service Connect, sin endpoint público ni peering. Solo se conectan los proyectos de `project_allowlist` (el del sandbox más `proyectos_permitidos`).
- El índice desplegado en ese endpoint con una réplica mínima en `e2-standard-2` y hasta `replicas_max` (2 por defecto).
- El lado consumidor de PSC: una IP interna en la subred del equipo y la regla de reenvío hacia el service attachment del índice desplegado.

## Cómo se usa

Los vectores se generan con los modelos de embeddings de Vertex AI, que la política de `vertex-models` deja usar, y se suben al índice:

```python
from google.cloud import aiplatform
from vertexai.language_models import TextEmbeddingModel

aiplatform.init(project="redesaura-aisbx-analitica", location="us-central1")
modelo = TextEmbeddingModel.from_pretrained("text-embedding-005")
vectores = modelo.get_embeddings(["texto del documento"])

indice = aiplatform.MatchingEngineIndex("<salida indice>")
indice.upsert_datapoints(datapoints=[
    {"datapoint_id": "doc-1", "feature_vector": vectores[0].values},
])
```

Las consultas van por la IP de PSC, desde la subred del equipo:

```python
endpoint = aiplatform.MatchingEngineIndexEndpoint("<salida endpoint>")
endpoint.private_service_connect_ip_address = "<salida ip_psc>"
endpoint.match(deployed_index_id="<salida indice_desplegado>", queries=[consulta], num_neighbors=10)
```

## CMEK

El índice y el index endpoint no tienen opción de llave propia en el proveedor que usamos (6.50), y la política de CMEK obligatorio de `ai-sandbox` incluye Vertex AI, así que el apply fallaría. Por eso `5-sandboxes` no usa este módulo: con `vector-search` en `allowed_services` el equipo tiene la API `aiplatform` activa y `roles/aiplatform.user` (científicos de datos e ingenieros ML), que alcanza para crear el índice, el index endpoint y desplegarlo con la API REST de Vertex AI, que sí acepta `encryptionSpec.kmsKeyName`. La llave es la `aiplatform` de `llaves_cmek` de 2-security en la región; el agente de Vertex AI del sandbox ya puede usarla. Las llamadas se hacen desde dentro del perímetro (por ejemplo desde Workbench):

```bash
REGION=us-central1
PROYECTO=<prefijo>-aisbx-<equipo>
LLAVE=projects/<proyecto de seguridad>/locations/us-central1/keyRings/<anillo>/cryptoKeys/aiplatform
API=https://${REGION}-aiplatform.googleapis.com/v1/projects/${PROYECTO}/locations/${REGION}
TOKEN=$(gcloud auth print-access-token)

# 1. Índice con streaming, 768 dimensiones (text-embedding-005) y la llave aiplatform
curl -X POST -H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" "${API}/indexes" -d '{
  "displayName": "<equipo>-indice",
  "indexUpdateMethod": "STREAM_UPDATE",
  "metadata": {"config": {
    "dimensions": 768, "approximateNeighborsCount": 150,
    "distanceMeasureType": "DOT_PRODUCT_DISTANCE", "featureNormType": "UNIT_L2_NORM",
    "shardSize": "SHARD_SIZE_SMALL",
    "algorithmConfig": {"treeAhConfig": {"leafNodeEmbeddingCount": 500, "leafNodesToSearchPercent": 7}}
  }},
  "encryptionSpec": {"kmsKeyName": "'"${LLAVE}"'"}
}'

# 2. Index endpoint solo por Private Service Connect, con la misma llave
curl -X POST -H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" "${API}/indexEndpoints" -d '{
  "displayName": "<equipo>-endpoint",
  "privateServiceConnectConfig": {"enablePrivateServiceConnect": true, "projectAllowlist": ["'"${PROYECTO}"'"]},
  "encryptionSpec": {"kmsKeyName": "'"${LLAVE}"'"}
}'

# 3. Desplegar el índice (los dos pasos anteriores devuelven operaciones; los IDs salen al terminar)
curl -X POST -H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" \
  "${API}/indexEndpoints/<id endpoint>:deployIndex" -d '{
  "deployedIndex": {
    "id": "<equipo>_desplegado",
    "index": "projects/'"${PROYECTO}"'/locations/'"${REGION}"'/indexes/<id indice>",
    "dedicatedResources": {"machineSpec": {"machineType": "e2-standard-2"}, "minReplicaCount": 1, "maxReplicaCount": 2}
  }
}'
```

Con el índice desplegado, `GET ${API}/indexEndpoints/<id endpoint>` devuelve el service attachment en `deployedIndexes[].privateEndpoints.serviceAttachment`. El lado consumidor (IP interna en la subred del equipo y regla de reenvío hacia ese attachment) lo crea plataforma, porque los perfiles del equipo no crean recursos de red. Para borrar: `undeployIndex`, y después `DELETE` del endpoint y del índice; el índice desplegado cobra por hora aunque nadie lo consulte.

Cuando el proveedor permita la llave, se agrega `encryption_spec` a `google_vertex_ai_index` y `google_vertex_ai_index_endpoint` y se vuelve a instanciar el módulo en `5-sandboxes`.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto del sandbox |
| `region` | `us-central1` por defecto |
| `nombre` | Prefijo de los recursos, por ejemplo `redesaura-aisbx-analitica` |
| `dimensiones` | 768 por defecto |
| `distancia` | `DOT_PRODUCT_DISTANCE` por defecto |
| `tipo_maquina` | `e2-standard-2` por defecto |
| `replicas_max` | 2 por defecto |
| `proyectos_permitidos` | Proyectos extra que pueden conectarse por PSC |
| `red`, `subred` | VPC y subred compartidas para la IP de PSC |
| `etiquetas` | Deben incluir team, owner, cost_center, expires y managed_by |

## Salidas

`indice`, `endpoint`, `indice_desplegado` e `ip_psc`.

## Requisitos fuera del módulo

El proyecto del sandbox necesita `compute.networkUser` sobre la subred del equipo para la IP de PSC.
