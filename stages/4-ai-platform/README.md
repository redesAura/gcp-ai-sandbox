# 4-ai-platform

Esta etapa monta la plataforma de IA compartida dentro de la carpeta `ai-sandbox`: los proyectos `ai-platform` y `ai-data`, el lago de datos con su canal de anonimización y el clúster de GKE con GPU que usan todos los equipos. Los sandboxes de cada equipo los crea después `5-sandboxes`.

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
| `<prefijo>-ai-platform` | `snet-ai-platform-usc1` y `snet-ai-platform-use4` (región alterna para GPU) | compute, container, aiplatform, artifactregistry, notebooks, pubsub, iam, logging, monitoring |
| `<prefijo>-ai-data` | `snet-ai-data-usc1` | compute (para la Shared VPC), storage, bigquery, dlp, iam, logging |

Los agentes de servicio que cifran con CMEK (GKE, Vertex AI, Artifact Registry, Notebooks, Pub/Sub y DLP; Storage y BigQuery salen solos) se crean junto con el proyecto para que `2-security` pueda darles permisos sobre las llaves.

**Lago de datos** en `ai-data` ([`modules/data-lake`](../../modules/data-lake) y [`modules/dlp-pipeline`](../../modules/dlp-pipeline)):

- Zonas `raw` (tag `sensibilidad/alta`) y `curated` (tag `sensibilidad/baja`), cada una con bucket y dataset cifrados con las llaves `storage` y `bigquery` de la región principal.
- El agente de Sensitive Data Protection es la única cuenta que lee raw. Cada 24 h anonimiza lo nuevo de raw hacia curated y luego revisa curated para confirmar que no quedaron datos personales.
- `escritores_raw` cargan datos a raw sin poder leerlos; `lectores_curated` leen curated. Los dos empiezan vacíos. Los sandboxes reciben lectura de curated desde `5-sandboxes`.

**Clúster de GKE** en `ai-platform` ([`modules/gke-gpu`](../../modules/gke-gpu)): privado y regional sobre `snet-ai-platform-usc1`, con los rangos `gke-pods-usc1` y `gke-services-usc1`, control plane en el `/28` de `rangos_control_plane_gke` y etcd y discos cifrados con la llave `compute`. Al control plane solo llegan la subred de plataforma y el bloque de sandboxes, porque los ingenieros de ML usan `kubectl` desde Workbench en su sandbox. Los pools de GPU salen de `gpu_node_pools`; por defecto, un pool `l4` (`g2-standard-8`, `nvidia-l4`, hasta 8 nodos, Spot) que escala desde cero.

Con `region = "us-east4"` el clúster y el lago se van a esa región, con `snet-ai-platform-use4` y sus rangos y las llaves de us-east4.

## Orden de aplicación

Los agentes de servicio de `ai-platform` y `ai-data` necesitan permisos sobre las llaves CMEK antes de crear buckets, datasets y el clúster, y esos permisos los da `2-security` con `proyectos_ia` ([ADR 0003](../../docs/adr/0003-controles-de-seguridad.md)). Por eso la primera vez se aplica en tres pasos:

1. Crear solo los proyectos:
   ```
   terraform apply -var-file=terraform.tfvars -target=module.proyecto
   ```
2. Volver a aplicar `2-security` con los números del output `proyectos` en `proyectos_ia`:
   ```hcl
   proyectos_ia = {
     ai-platform = "<proyectos[\"ai-platform\"].numero>"
     ai-data     = "<proyectos[\"ai-data\"].numero>"
   }
   ```
   Así los agentes reciben `cryptoKeyEncrypterDecrypter` sobre las llaves y los dos proyectos entran al perímetro de VPC-SC.
3. Aplicar esta etapa completa:
   ```
   terraform apply -var-file=terraform.tfvars
   ```

Después de la primera vez basta con el paso 3.

## Entradas

| Variable | De dónde sale |
|---|---|
| `prefijo_empresa`, `region`, `billing_account` | Valores de la organización |
| `carpeta_ai_sandbox` | `carpetas["ai_sandbox"]` de 1-org |
| `valores_tags` | `valores_tags` de 1-org |
| `llaves_cmek` | `llaves_cmek` de 2-security |
| `proyecto_host`, `red_spoke`, `subredes`, `rangos_control_plane_gke`, `bloque_sandboxes` | Salidas homónimas de 3-networks |
| `gpu_node_pools` | Pools de GPU del clúster |
| `escritores_raw`, `lectores_curated` | Miembros IAM del lago; vacíos por defecto |
| `owner`, `cost_center` | Etiquetas |

## Salidas

| Output | Forma |
|---|---|
| `proyectos` | `{ ai-platform, ai-data }` => `{ id, numero }`; los números van a `proyectos_ia` de 2-security |
| `lago_datos` | `{ proyecto, buckets = { raw, curated }, datasets = { raw, curated } }` |
| `gke` | `{ nombre, region, id }` |

`repositorios`, `vertex` y `cost_guard`, que también lista el [contrato](../../docs/contratos-entre-etapas.md), se agregan en los siguientes sprints.

Las pruebas están en `tests/` y corren con `terraform test` usando proveedores simulados.
