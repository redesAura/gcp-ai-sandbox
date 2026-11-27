# project-factory

Crea un proyecto dentro de la carpeta `ai-sandbox`, listo para usar: con facturación, etiquetas, APIs activas, los agentes de servicio que necesitan las llaves CMEK y, si se pide, conectado a la Shared VPC de `net-hub`. Hoy lo usa `4-ai-platform` para `<prefijo>-ai-platform` y `<prefijo>-ai-data`; `5-sandboxes` lo usará para cada `<prefijo>-aisbx-<equipo>`.

El proyecto nace sin la red default (`auto_create_network = false`) y las APIs no se desactivan al destruir el proyecto.

## Agentes de servicio

Para dar permisos sobre una llave CMEK, el agente de servicio del proyecto tiene que existir antes. Los servicios de `identidades` se crean con `google_project_service_identity` (proveedor `google-beta`). Storage y BigQuery son la excepción: su agente sale de los data sources `google_storage_project_service_account` y `google_bigquery_default_service_account`, que se leen siempre que su API esté en `apis`. Todos quedan en la salida `agentes`.

## Shared VPC

Si se define `proyecto_host`, el proyecto se conecta como proyecto de servicio (requiere `compute.googleapis.com` en `apis`) y en cada subred de `subredes` recibe `roles/compute.networkUser`:

- la cuenta de APIs de Google, `<número>@cloudservices.gserviceaccount.com`;
- si `container.googleapis.com` está en `apis`, también el agente de GKE, `service-<número>@container-engine-robot.iam.gserviceaccount.com`, que además recibe `roles/container.hostServiceAgentUser` en el proyecto host;
- si `notebooks.googleapis.com` está en `apis`, el agente de Workbench, `service-<número>@gcp-sa-notebooks.iam.gserviceaccount.com`;
- si `tpu.googleapis.com` está en `apis`, el agente de TPU, `service-<número>@cloud-tpu.iam.gserviceaccount.com`.

Para que esos agentes existan antes del permiso, conviene incluir sus servicios en `identidades`.

## Cuotas de GPU

`cuotas_gpu` fija el máximo de GPU por familia en `region` con `google_cloud_quotas_quota_preference` (servicio `compute.googleapis.com`, dimensiones `region` y `gpu_family`). Cada familia crea dos preferencias: `GPUS-PER-GPU-FAMILY-per-project-region` para GPU bajo demanda y `PREEMPTIBLE-GPUS-PER-GPU-FAMILY-per-project-region` para Spot, porque las VM Spot consumen esa cuota aparte. Requiere `compute.googleapis.com` y `cloudquotas.googleapis.com` en `apis`. Además crea una preferencia `GPUS-ALL-REGIONS-per-project` (cuota global, sin dimensiones) igual a la suma de las GPU bajo demanda, porque en proyectos nuevos suele ser 0 y bloquearía cualquier GPU. Cloud Quotas exige un correo de contacto para pedir aumentos, así que `contacto_cuotas` es obligatorio cuando `cuotas_gpu` no está vacío.

Familias válidas: `nvidia-l4`, `nvidia-t4`, `nvidia-a100`, `nvidia-a100-80gb`, `nvidia-h100`, `nvidia-h100-mega`. Los topes sin aprobación (4 L4, 1 A100; H100 y TPU solo con solicitud) los revisa la política de conftest sobre el archivo del equipo, no este módulo. Las cuotas de TPU y las de GPU de Vertex AI son de otros servicios y no se manejan aquí.

## Entradas

| Variable | Descripción |
|---|---|
| `project_id` | ID del proyecto: 6 a 30 caracteres `[a-z0-9-]`, empieza con letra |
| `nombre` | Nombre visible; por defecto, `project_id` |
| `carpeta` | `folders/<id>` |
| `billing_account` | `XXXXXX-XXXXXX-XXXXXX` |
| `etiquetas` | Deben incluir `team`, `owner`, `cost_center`, `expires` y `managed_by` |
| `apis` | APIs a activar |
| `identidades` | Servicios cuyo agente debe existir; cada uno debe estar en `apis` |
| `proyecto_host` | Host de Shared VPC, o `null` (por defecto) |
| `subredes` | Nombre => id o self_link de la subred; requiere `proyecto_host` |
| `politica_borrado` | `PREVENT` (por defecto), `DELETE` o `ABANDON` |
| `region` | Región de las cuotas de GPU: `us-central1` (por defecto) o `us-east4` |
| `cuotas_gpu` | Familia => máximo de GPU, como `{ nvidia-l4 = 4, nvidia-a100 = 1 }` |
| `contacto_cuotas` | Correo de contacto de Cloud Quotas; obligatorio con `cuotas_gpu`, por defecto `null` |

## Salidas

| Salida | Descripción |
|---|---|
| `project_id` | ID del proyecto |
| `numero` | Número del proyecto |
| `agentes` | Servicio => correo de su agente |
| `cuotas_gpu` | `<familia>/<demanda\|spot>` => nombre de la preferencia de cuota, más `todas/demanda` para la cuota global |

## Ejemplo

```hcl
module "ai_platform" {
  source = "../../modules/project-factory"

  project_id      = "redesaura-ai-platform"
  carpeta         = var.carpeta_ai_sandbox
  billing_account = var.billing_account
  etiquetas       = local.etiquetas
  apis            = ["compute.googleapis.com", "container.googleapis.com", "storage.googleapis.com", "aiplatform.googleapis.com"]
  identidades     = ["container.googleapis.com", "aiplatform.googleapis.com"]

  proyecto_host = var.proyecto_host
  subredes = {
    snet-ai-platform-usc1 = var.subredes["snet-ai-platform-usc1"].id
  }
}
```

Las pruebas están en `tests/` y corren con `terraform test` usando proveedores simulados.
