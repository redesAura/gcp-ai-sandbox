# vertex-training

Lo que necesita un sandbox para entrenar y ajustar modelos con Vertex AI Training. La fábrica de sandboxes (`5-sandboxes`) lo usa cuando el equipo tiene `vertex-training` en `allowed_services`.

## Qué crea

- Un bucket de staging (`<nombre>-staging`) para el código, los checkpoints y los artefactos de los trabajos: CMEK de storage, acceso uniforme, sin acceso público y borrado de objetos a los `dias_staging` días (30 por defecto). No guarda versiones porque todo lo que tiene es temporal; el modelo final va a Model Registry.
- Una instancia de TensorBoard con CMEK de aiplatform, donde los trabajos escriben sus métricas.
- El metadata store `default` de Vertex ML Metadata con CMEK de aiplatform. Lo usan Experiments y el linaje de modelos. Tiene que existir con la llave antes del primer experimento; si Vertex lo crea solo, queda con la llave de Google.
- Una cuenta de servicio para los trabajos (`sa-vertex-training`) con lo mínimo: `aiplatform.user` y `logging.logWriter` en el proyecto, `storage.objectAdmin` en el bucket de staging y `artifactregistry.reader` en el repositorio de imágenes que se le pasa.

## Cómo se usa

Los trabajos de entrenamiento, el registro de modelos y los experimentos no son recursos de Terraform: el equipo los lanza con el SDK o con `gcloud`. Todo trabajo debe usar la cuenta de servicio, la imagen del repositorio compartido, la llave de aiplatform (la política de organización rechaza lo que no tenga CMEK) y Spot:

```python
from google.cloud import aiplatform
from google.cloud.aiplatform.compat.types import custom_job

aiplatform.init(
    project="redesaura-aisbx-analitica",
    location="us-central1",
    staging_bucket="gs://redesaura-aisbx-analitica-staging",
    encryption_spec_key_name="<llave aiplatform>",
    experiment="ajuste-llama",
    experiment_tensorboard="<salida tensorboard>",
)

trabajo = aiplatform.CustomJob(
    display_name="ajuste-llama",
    worker_pool_specs=[{
        "machine_spec": {"machine_type": "g2-standard-8", "accelerator_type": "NVIDIA_L4", "accelerator_count": 1},
        "replica_count": 1,
        "container_spec": {"image_uri": "us-central1-docker.pkg.dev/redesaura-ai-platform/<repo>/ajuste:1.0"},
    }],
)

trabajo.run(
    service_account="<salida cuenta_servicio>",
    tensorboard="<salida tensorboard>",
    scheduling_strategy=custom_job.Scheduling.Strategy.SPOT,
)
```

Con `gcloud` lo mismo va en un archivo de configuración con `scheduling: { strategy: SPOT }` y se lanza con `gcloud ai custom-jobs create --region=us-central1 --config=trabajo.yaml`.

Al terminar, el modelo se registra en Model Registry, también con la llave:

```python
aiplatform.Model.upload(
    display_name="llama-ajustado",
    artifact_uri="gs://redesaura-aisbx-analitica-staging/ajuste-llama/modelo",
    serving_container_image_uri="<imagen de serving>",
    encryption_spec_key_name="<llave aiplatform>",
)
```

Un trabajo Spot puede ser interrumpido; el código debe guardar checkpoints en el bucket y retomar desde el último.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto del sandbox |
| `region` | `us-central1` por defecto |
| `nombre` | Prefijo de los recursos, por ejemplo `redesaura-aisbx-analitica` |
| `cuenta_servicio_id` | `sa-vertex-training` por defecto |
| `repositorio` | ID del repositorio de Artifact Registry con las imágenes |
| `llave_aiplatform`, `llave_storage` | IDs de las llaves CMEK |
| `dias_staging` | 30 por defecto |
| `etiquetas` | Deben incluir team, owner, cost_center, expires y managed_by |

## Salidas

`bucket`, `tensorboard`, `metadata_store` y `cuenta_servicio`.

## Requisitos fuera del módulo

- El agente de Vertex AI del proyecto (`service-<número>@gcp-sa-aiplatform.iam.gserviceaccount.com`) necesita `cryptoKeyEncrypterDecrypter` sobre la llave de aiplatform, y el de Cloud Storage (`service-<número>@gs-project-accounts.iam.gserviceaccount.com`) sobre la llave de storage.
- Quien lanza los trabajos necesita `iam.serviceAccountUser` sobre la cuenta de entrenamiento.
- La cuota de GPU de entrenamiento (por ejemplo `custom_model_training_nvidia_l4_gpus`) es por proyecto y sale de `gpu_quota` del archivo de equipo.
