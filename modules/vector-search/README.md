# vector-search

Un índice de Vertex AI Vector Search por equipo, para RAG y búsqueda semántica. La fábrica de sandboxes (`5-sandboxes`) lo usa cuando el equipo tiene `vector-search` en `allowed_services`.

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

El índice y el index endpoint no tienen opción de llave propia en el proveedor que usamos (6.50), así que quedan con la llave de Google. La política de CMEK obligatorio de `ai-sandbox` incluye Vertex AI y puede rechazar su creación; hasta subir el proveedor, los sandboxes con Vector Search necesitan una excepción a esa política o esperar a la versión que lo soporte.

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
