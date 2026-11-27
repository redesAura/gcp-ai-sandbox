# 4-ai-platform

Esta etapa monta la plataforma de IA compartida dentro de la carpeta `ai-sandbox`: los proyectos `ai-platform` y `ai-data`, el lago de datos con su canal de anonimización, el clúster de GKE con GPU que usan todos los equipos, la base de MLOps, los guardrails de Model Armor, el apagado por costo (`cost-guard`) y la observabilidad. Los sandboxes de cada equipo los crea después `5-sandboxes`.

Se aplica con la cuenta `sa-4-ai-platform` y el estado vive en `gs://redesaura-tfstate/4-ai-platform/`:

```
terraform init -backend-config="bucket=redesaura-tfstate"
terraform plan -var-file=terraform.tfvars
```

Los valores de entrada salen de los outputs de `1-org`, `2-security` y `3-networks`; [`terraform.tfvars.example`](terraform.tfvars.example) dice de dónde sale cada uno.

## Qué crea

**Proyectos** ([`modules/project-factory`](../../modules/project-factory)), los dos conectados como proyectos de servicio a la Shared VPC de `net-hub`:

| Proyecto | Subredes | APIs |
|---|---|---|
| `<prefijo>-ai-platform` | `snet-ai-platform-usc1` y `snet-ai-platform-use4` (región alterna para GPU) | compute, container, aiplatform, artifactregistry, notebooks, pubsub, modelarmor, storage, bigquery, iam, logging, monitoring, cloudfunctions, cloudbuild, run, eventarc |
| `<prefijo>-ai-data` | `snet-ai-data-usc1` | compute (para la Shared VPC), storage, bigquery, dlp, iam, logging |

Los agentes de servicio que cifran con CMEK se crean junto con el proyecto para que `2-security` pueda darles permisos sobre las llaves. `local.servicios_cmek` deduce de las APIs activas qué llaves usa cada proyecto (`ai-platform`: storage, bigquery, compute, aiplatform, artifactregistry, pubsub y run; `ai-data`: storage y bigquery) y la etapa fuerza con `identidades` el agente de cada una: GKE, Notebooks, Vertex AI, Artifact Registry, Cloud Functions, Cloud Run y Pub/Sub. La llave `artifactregistry` pide también los agentes de Cloud Functions y Cloud Run porque la función de `cost-guard` compila su imagen en un repositorio con CMEK. Los de Storage y BigQuery salen de los data sources de `project-factory` y el de Compute Engine existe al activar la API. `ai-data` también crea el agente de DLP.

**Lago de datos** en `ai-data` ([`modules/data-lake`](../../modules/data-lake) y [`modules/dlp-pipeline`](../../modules/dlp-pipeline)):

- Zonas `raw` (tag `sensibilidad/alta`), solo con bucket, y `curated` (tag `sensibilidad/baja`), con bucket y dataset que se carga desde ese bucket, cifrados con las llaves `storage` y `bigquery` de la región principal. Raw no tiene dataset porque la anonimización de Sensitive Data Protection solo cubre archivos de Cloud Storage.
- El agente de Sensitive Data Protection es la única cuenta que lee raw. Cada 24 h anonimiza lo nuevo de raw hacia curated y luego revisa curated para confirmar que no quedaron datos personales.
- `escritores_raw` suben archivos al bucket raw sin poder leerlos; `lectores_curated` leen curated. Los dos empiezan vacíos. Los sandboxes reciben lectura de curated desde `5-sandboxes`.

**Clúster de GKE** en `ai-platform` ([`modules/gke-gpu`](../../modules/gke-gpu)): privado y regional sobre `snet-ai-platform-usc1`, con los rangos `gke-pods-usc1` y `gke-services-usc1`, control plane en el `/28` de `rangos_control_plane_gke` y etcd y discos cifrados con la llave `compute`. Al endpoint IP del control plane solo llegan la subred de plataforma y el bloque de sandboxes, también desde la región alterna. El endpoint DNS lo controlan IAM y el perímetro de VPC-SC: los grupos de `grupos_gke` reciben `roles/container.developer` en `ai-platform` y lo usan con `kubectl`. Los pools de GPU salen de `gpu_node_pools`; por defecto, un pool `l4` (`g2-standard-8`, `nvidia-l4`, hasta 8 nodos, Spot) que escala desde cero. L4 no está en todas las zonas, así que un pool sin `zonas` se fija a las zonas con L4 de la región: `us-central1-a`, `-b` y `-c`, o `us-east4-a` y `-c` (hay que confirmarlas contra `gcloud compute accelerator-types list` antes de aplicar). Un pool con otro acelerador debe traer sus propias `zonas`.

**MLOps** en `ai-platform` ([`modules/mlops`](../../modules/mlops)): repositorios de Artifact Registry `<prefijo>-mlops-docker` y `<prefijo>-mlops-kfp` con la llave `artifactregistry`, el bucket `<prefijo>-mlops-pipelines` con la llave `storage`, el metadata store de Vertex AI (linaje) con la llave `aiplatform` y la cuenta de servicio de los pipelines. La tienda en línea de Feature Store queda apagada: no acepta CMEK en el proveedor 6.50 y la política de CMEK la rechazaría (`vertex.feature_store` sale `null`). TensorBoard es de cada equipo y lo crea `5-sandboxes` (módulo `vertex-training`). Los índices e index endpoints de Vector Search no los crea Terraform: el proveedor 6.50 no les pone CMEK, así que cada equipo con `vector-search` los crea con la API REST de Vertex AI (`encryptionSpec`), como explica [`modules/vector-search`](../../modules/vector-search).

**Guardrails** en `ai-platform` ([`modules/ai-guardrails`](../../modules/ai-guardrails)): una plantilla de Model Armor (`<prefijo>-guardrails`) en modo inspeccionar y bloquear, un piso de Model Armor en la carpeta `ai-sandbox` que revisa toda llamada a Vertex AI aunque no pida plantilla, y el dataset `<prefijo>_guardrails_registro` cifrado con la llave `bigquery` para el registro de peticiones y respuestas de los endpoints de la plataforma (sin tablas: Vertex AI crea la de cada endpoint; los sandboxes tienen sus propios datasets en `5-sandboxes`). Las particiones se borran a los `prompt_log_retention_days` días (90 por defecto). El agente de Vertex AI de `ai-platform` recibe `roles/modelarmor.user` para que el piso revise también las llamadas de los pipelines.

**Apagado por costo** en `ai-platform` ([`modules/cost-guard`](../../modules/cost-guard)): el tópico `<prefijo>-cost-guard-avisos` (llave `pubsub`) al que publican los presupuestos de cada sandbox y la alerta de GPU ociosa, y la función `<prefijo>-cost-guard-apagado` (llaves `storage` y `artifactregistry`) que al 100 % del presupuesto detiene VM con GPU, TPU VM y Workbench, escala a cero los node pools con GPU, retira los modelos de los endpoints y cancela los trabajos de entrenamiento y pipelines de Vertex AI en curso. Los presupuestos los crea `5-sandboxes`. Esta etapa no le da permisos fuera de `ai-platform`: para actuar dentro de los sandboxes, la cuenta de la función (`cost_guard.cuenta_funcion`) recibe el rol personalizado de organización `apagadoCostGuard` en la carpeta `ai-sandbox/equipos`, que da `1-org` en su segunda pasada. No tiene roles predefinidos ni permisos en `ai-sandbox`, así que nunca apaga `ai-platform` ni `ai-data`.

**Observabilidad** en `ai-platform` ([`modules/observability`](../../modules/observability)): tablero de uso de GPU, Vertex AI y tokens, alerta de GPU ociosa que llama a `cost-guard`, SLO de la API de Vertex AI y la vista `costo_por_equipo` sobre la exportación de facturación de `1-org`. La vista va en `region_facturacion` (la del dataset de facturación) con la llave `bigquery` de esa región, porque BigQuery no permite vistas entre regiones. La vista solo se crea con `crear_vista_costos = true`: BigQuery la rechaza si la tabla de la exportación no existe, y esa tabla aparece después de activar la exportación en la consola de Billing y de que Google escriba la primera vez. Para crearla, `sa-4-ai-platform` lee el dataset `facturacion` (`roles/bigquery.dataViewer`, lo da `1-org`) y el proyecto `logging` debe estar en el perímetro (`proyectos_perimetro_extra` de 2-security).

**Permisos para 5-sandboxes.** Si se da `cuenta_sandboxes`, `sa-5-sandboxes` recibe permisos solo sobre recursos puntuales, nunca de administrador. Donde cambia IAM, usa un rol personalizado con solo `get`, `getIamPolicy` y `setIamPolicy` del recurso, y una condición (`modifiedGrantsByRole`) que solo le deja dar un rol:

| Recurso | Rol | Solo puede dar | Para |
|---|---|---|---|
| Tópico de `cost-guard` | `concesorTopicoCostGuard` (ai-platform) | `roles/pubsub.publisher` | Conectar el presupuesto de cada sandbox |
| Bucket curated | `concesorCurated` (ai-data) | `roles/storage.objectViewer` | Dar a cada equipo lectura de sus rutas |
| Repositorios `docker` y `kfp` | `concesorRepositorios` (ai-platform) | `roles/artifactregistry.reader` | Dar lectura a cada sandbox |
| Proyecto `ai-platform` | `roles/resourcemanager.projectIamAdmin` | `roles/container.clusterViewer` | Que los ingenieros de ML vean el clúster compartido |
| Proyecto `ai-platform` | `roles/monitoring.metricsScopesAdmin` | - | Agregar cada sandbox al alcance de métricas |

Con `region = "us-east4"` el clúster, el lago, MLOps y los guardrails se van a esa región, con `snet-ai-platform-use4` y sus rangos y las llaves de us-east4. El piso de Model Armor es de la carpeta y no depende de la región. La lista de modelos permitidos la pone `1-org`, que es la etapa de políticas de organización.

## Primer trabajo con GPU

[`k8s/`](k8s) tiene dos manifiestos para probar el clúster:

- `storageclass-cmek.yaml`: StorageClass `pd-balanced-cmek` que cifra los discos con la llave `compute`. La política de CMEK de `ai-sandbox` rechaza los discos de la StorageClass por defecto, así que todo PersistentVolumeClaim debe pedir esta. `LLAVE_COMPUTE` se reemplaza por `llaves_cmek["<región>"]["compute"]`, el mismo valor que recibe esta etapa.
- `job-nvidia-smi.yaml`: Job que pide una GPU en un nodo Spot con L4 y corre `nvidia-smi`. Su salida es la evidencia del hito. Como los sandboxes no salen a Docker Hub, la imagen `nvidia/cuda:12.4.1-base-ubuntu22.04` se copia antes al repositorio `<prefijo>-mlops-docker` (output `repositorios["docker"]`) y `IMAGEN` se reemplaza por su dirección en `<región>-docker.pkg.dev`.

Con un miembro de `grupos_gke`, desde Workbench en un sandbox o desde una IP de `rangos_ip_corporativos` de 2-security (fuera de eso el perímetro rechaza la llamada):

```
gcloud container clusters get-credentials <prefijo>-gke-gpu --region us-central1 --project <prefijo>-ai-platform --dns-endpoint
sed "s|LLAVE_COMPUTE|<llave compute>|" k8s/storageclass-cmek.yaml | kubectl apply -f -
sed "s|IMAGEN|<imagen>|" k8s/job-nvidia-smi.yaml | kubectl apply -f -
kubectl logs -f job/nvidia-smi
```

El pool `l4` escala desde cero, así que el pod espera unos minutos a que el autoscaler cree el nodo.

## Orden de aplicación

Los agentes de servicio de `ai-platform` y `ai-data` necesitan permisos sobre las llaves CMEK antes de crear buckets, datasets, repositorios, el metadata store y el clúster, y esos permisos los da `2-security` con `proyectos_ia` ([ADR 0003](../../docs/adr/0003-controles-de-seguridad.md)). Por eso la primera vez se sigue el orden de [`docs/contratos-entre-etapas.md`](../../docs/contratos-entre-etapas.md#orden-de-aplicación), después de `0-bootstrap`, `1-org`, `2-security` (con `proyectos_ia = {}`) y `3-networks`:

1. Crear solo los proyectos:
   ```
   terraform apply -var-file=terraform.tfvars -target=module.proyecto
   ```
2. Volver a aplicar `2-security` con el número y los servicios CMEK del output `proyectos` en `proyectos_ia`:
   ```hcl
   proyectos_ia = {
     ai-platform = {
       numero    = "<proyectos[\"ai-platform\"].numero>"
       servicios = <proyectos[\"ai-platform\"].servicios_cmek>
     }
     ai-data = {
       numero    = "<proyectos[\"ai-data\"].numero>"
       servicios = <proyectos[\"ai-data\"].servicios_cmek>
     }
   }
   ```
   Así solo los agentes que existen en cada proyecto reciben `cryptoKeyEncrypterDecrypter` sobre las llaves, y los dos proyectos entran al perímetro de VPC-SC.
3. Aplicar esta etapa completa, con `cuenta_sandboxes` = `cuentas_por_etapa["5-sandboxes"]` de 0-bootstrap para que `sa-5-sandboxes` reciba sus permisos sobre los recursos compartidos:
   ```
   terraform apply -var-file=terraform.tfvars
   ```
4. Volver a aplicar `1-org` con `cuenta_cost_guard` = `cost_guard.cuenta_funcion` (segunda pasada), para que la función pueda apagar recursos en `ai-sandbox/equipos`.
5. Aplicar `5-sandboxes`.

Cuando Google escriba la primera exportación de facturación, se vuelve a aplicar esta etapa con `crear_vista_costos = true` (ver Observabilidad).

Después de la primera vez basta con el paso 3. Si la etapa ya estaba aplicada desde el sprint 3, se repiten los pasos 1 a 3 una vez: el paso 1 activa las APIs nuevas de `ai-platform` (Model Armor, Storage y BigQuery; en el sprint 5, Cloud Functions, Cloud Build, Cloud Run y Eventarc) y crea sus agentes, y el paso 2 les da permisos sobre las llaves antes de crear los recursos que las usan.

El piso de Model Armor se aplica sobre la carpeta, así que la cuenta `sa-4-ai-platform` necesita `roles/modelarmor.floorSettingsAdmin` en `ai-sandbox` (lo da `1-org`). Dentro de `ai-platform` no necesita roles extra porque creó el proyecto y es su dueña.

## Entradas

| Variable | De dónde sale |
|---|---|
| `prefijo_empresa`, `region`, `billing_account` | Valores de la organización |
| `carpeta_ai_sandbox` | `carpetas["ai_sandbox"]` de 1-org |
| `valores_tags` | `valores_tags` de 1-org |
| `llaves_cmek` | `llaves_cmek` de 2-security |
| `proyecto_host`, `red_spoke`, `subredes`, `rangos_control_plane_gke`, `bloque_sandboxes` | Salidas homónimas de 3-networks |
| `gpu_node_pools` | Pools de GPU del clúster |
| `grupos_gke` | Grupos (`group:`) con `roles/container.developer` en `ai-platform`; vacío por defecto |
| `prompt_log_retention_days` | Días del registro de peticiones; 90 por defecto, de 1 a 3650 |
| `dataset_facturacion` | `dataset_facturacion` de 1-org |
| `region_facturacion` | Región del dataset de facturación (la `region` de 1-org); `us-central1` por defecto |
| `crear_vista_costos` | `true` cuando la tabla `gcp_billing_export_v1_...` ya existe en `dataset_facturacion`; `false` por defecto |
| `cuenta_sandboxes` | `cuentas_por_etapa["5-sandboxes"]` de 0-bootstrap; `null` no da permisos |
| `escritores_raw`, `lectores_curated` | Miembros IAM del lago; vacíos por defecto |
| `owner`, `cost_center` | Etiquetas |

## Salidas

| Output | Forma |
|---|---|
| `proyectos` | `{ ai-platform, ai-data }` => `{ id, numero, servicios_cmek }`; `numero` y `servicios_cmek` van a `proyectos_ia` de 2-security como `{ numero, servicios }` |
| `lago_datos` | `{ proyecto, buckets = { raw, curated }, datasets = { curated } }` |
| `gke` | `{ nombre, region, id }` |
| `repositorios` | formato (`docker`, `kfp`) => ID del repositorio |
| `urls_repositorios` | formato => `<región>-<formato>.pkg.dev/<proyecto>/<repo>` |
| `vertex` | `{ metadata_store, feature_store, bucket_pipelines, cuenta_pipelines, plantilla_model_armor, piso_model_armor, dataset_registro, prefijo_tabla_registro }` |
| `cost_guard` | `{ topico, funcion, cuenta_funcion }`; `topico` va a los presupuestos de 5-sandboxes y `cuenta_funcion` a `cuenta_cost_guard` de 1-org |
| `observabilidad` | `{ tablero, alerta_gpu_ociosa, slo, vista_costos }`; `vista_costos` es `null` mientras `crear_vista_costos` sea `false` |

`vertex.prefijo_tabla_registro` (`bq://<proyecto>.<dataset>`) es para los endpoints de la plataforma, que le agregan `.<tabla>` con un nombre propio; los endpoints de `5-sandboxes` registran en el dataset de cada sandbox. `5-sandboxes` usa `repositorios["docker"]` para las imágenes (y `urls_repositorios["docker"]` como base de las imágenes de agentes en `imagenes_agentes`) y `vertex.plantilla_model_armor` en sus agentes.

Las pruebas están en `tests/` y corren con `terraform test` usando proveedores simulados.
