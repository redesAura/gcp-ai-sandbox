# mlops

La base de MLOps de la plataforma compartida: repositorios de artefactos, el bucket de los pipelines, el registro de linaje y Feature Store. `4-ai-platform` lo instancia una vez en `<prefijo>-ai-platform`.

Los repositorios son compartidos (los sandboxes sacan de `docker` las imágenes de entrenamiento y de agentes), pero el bucket de pipelines, la cuenta de servicio de pipelines y el metadata store de `ai-platform` son del equipo de plataforma. Los sandboxes corren sus pipelines en su propio proyecto, con el bucket de staging, la cuenta de entrenamiento y el metadata store que crea `vertex-training` en `5-sandboxes`, así el linaje y los artefactos de un equipo no se mezclan con los de otro.

## Qué crea

- Repositorios de Artifact Registry con CMEK, uno por formato de `formatos` (por defecto `DOCKER` para imágenes de entrenamiento y servicio, y `KFP` para plantillas de pipelines). Se llaman `<nombre>-docker`, `<nombre>-kfp`. En docker las etiquetas son inmutables: `v1` siempre apunta a la misma imagen.
- El bucket raíz de los pipelines (`<nombre>-pipelines`) con CMEK, acceso uniforme, prevención de acceso público, versionado y soft delete de 7 días. Las versiones anteriores se borran a los `dias_version_no_actual` días (90 por defecto).
- El metadata store `default` de Vertex AI con CMEK (`google-beta`). Ahí Vertex AI Pipelines registra el linaje: qué dataset, qué código y qué parámetros produjeron cada modelo. Tiene que existir antes de la primera ejecución; si no, Vertex AI lo crea solo y sin CMEK.
- Opcionalmente, una tienda en línea de Feature Store optimizada (`feature_store`, `false` por defecto), que solo atiende por Private Service Connect. Los proyectos de `proyectos_feature_store` pueden conectarse; vacío deja solo el de la plataforma.
- La cuenta de servicio de los pipelines con `aiplatform.user` y `logging.logWriter` en el proyecto, `storage.objectUser` en el bucket y `artifactregistry.reader` en los repositorios. `usuarios_pipelines` puede lanzar pipelines con ella y `escritores_repositorios` puede subir imágenes y plantillas.

La tienda en línea de Feature Store está apagada por defecto porque el recurso no acepta llave CMEK en el proveedor 6.50: la cifraría Google y la política de CMEK obligatoria de `ai-sandbox` rechazaría su creación, así que el apply de `4-ai-platform` fallaría. `4-ai-platform` no la activa. Se puede prender con `feature_store = true` cuando el proveedor permita pasarle una llave (y se agregue al recurso); mientras tanto los equipos sirven sus features desde tablas de BigQuery, que sí usan nuestra llave.

## Qué no se crea con Terraform

- **Model Registry** no tiene recurso en Terraform. Un modelo entra al registro cuando un trabajo de entrenamiento o un pipeline lo sube (`aiplatform.Model.upload`, o el componente `ModelUploadOp`). Para una versión nueva se pasa `parent_model` con el modelo anterior, y Vertex AI le pone número de versión y alias (`default`, `produccion-candidato`).
- **Ejecuciones de pipelines.** Plataforma compila su pipeline, sube la plantilla al repositorio `kfp` y la lanza con `aiplatform.PipelineJob(template_path=..., pipeline_root="gs://<bucket_pipelines>", service_account=<cuenta_pipelines>, encryption_spec_key_name=<llave aiplatform>)`. Cada ejecución queda en el metadata store con sus artefactos de entrada y salida. Un sandbox hace lo mismo en su proyecto, con `pipeline_root` en su bucket de staging y su cuenta de entrenamiento.
- **Versiones de datasets.** Los datasets viven en la zona curated del lago (`data-lake`), con versionado de objetos y time travel de BigQuery. Un pipeline los registra como artefactos con su ruta y generación, y así el linaje dice qué versión exacta usó cada modelo.
- **Feature views.** Si la tienda está prendida, cada equipo crea las suyas sobre ella (`google_vertex_ai_feature_online_store_featureview`) apuntando a su tabla de BigQuery.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto de la plataforma (`<prefijo>-ai-platform`) |
| `region` | `us-central1` (por defecto) o `us-east4` |
| `nombre` | Prefijo de los recursos, por ejemplo `redesaura-mlops` |
| `formatos` | `DOCKER`, `KFP` y opcionalmente `PYTHON` |
| `feature_store` | Crea la tienda en línea (`false` por defecto, ver arriba) |
| `proyectos_feature_store` | Proyectos que pueden conectarse por PSC a la tienda |
| `llave_artifactregistry`, `llave_storage`, `llave_aiplatform` | IDs de `llaves_cmek` de 2-security |
| `usuarios_pipelines` | Miembros que lanzan pipelines con la cuenta de pipelines |
| `escritores_repositorios` | Miembros que suben imágenes y plantillas |
| `dias_version_no_actual` | Días que se guardan versiones anteriores en el bucket |
| `etiquetas` | Etiquetas obligatorias |

## Salidas

| Output | Forma |
|---|---|
| `repositorios` | formato (`docker`, `kfp`) => ID del repositorio |
| `urls_repositorios` | formato => `<región>-<formato>.pkg.dev/<proyecto>/<repo>` |
| `bucket_pipelines` | Nombre del bucket |
| `metadata_store` | ID del metadata store |
| `feature_store`, `adjunto_psc_feature_store` | ID de la tienda y su service attachment, o `null` |
| `cuenta_pipelines` | Correo de la cuenta de servicio |

## Requisitos fuera del módulo

APIs `artifactregistry`, `aiplatform` y `storage` activas. Los agentes de servicio de Artifact Registry, Cloud Storage y Vertex AI del proyecto necesitan `cryptoKeyEncrypterDecrypter` en sus llaves (lo da 2-security con `proyectos_ia`).
