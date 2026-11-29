# Contratos entre etapas

Qué recibe y qué entrega cada etapa. Si una etapa cambia un output de esta lista, hay que actualizar este archivo y las etapas que lo usan.

## Reglas generales

- Las etapas se pasan valores por variables, nunca con `terraform_remote_state`. Cada etapa trae un `terraform.tfvars.example` que dice de qué output sale cada valor.
- Terraform `>= 1.9.0, < 2.0.0`; proveedores `google` y `google-beta` `~> 6.0`, fijados en `6.50.0` por el `.terraform.lock.hcl` de cada directorio.
- Los módulos no declaran bloques `provider`: solo `versions.tf` con `required_providers`. Sus pruebas viven en `modules/<módulo>/tests/` y usan `mock_provider`.
- El estado vive en el bucket de 0-bootstrap con el nombre de la etapa como prefijo; el bucket se pasa con `terraform init -backend-config="bucket=..."`.
- Etiquetas obligatorias en todo recurso que las acepte: `team`, `owner`, `cost_center`, `expires`, `managed_by`.

## Nombres

| Recurso | Nombre |
|---|---|
| Proyectos de plataforma | `<prefijo>-ai-platform`, `<prefijo>-ai-data` |
| Proyecto de un sandbox | `<prefijo>-aisbx-<equipo>` |
| Recursos de un sandbox | `<prefijo>-aisbx-<equipo>-<recurso>` |

`<prefijo>` es la variable `prefijo_empresa` (hoy `redesaura`). `<equipo>` usa de 2 a 13 caracteres en minúsculas, números o guiones, para que el ID de proyecto no pase de 30.

## CMEK

Todo recurso dentro de `ai-sandbox` que guarde datos se cifra con una llave del output `llaves_cmek` de 2-security, con la forma `llaves_cmek[<región>][<servicio>]`. Servicios con llave: `storage`, `bigquery`, `compute`, `aiplatform`, `artifactregistry`, `pubsub`, `dataflow`, `run`, `secretmanager`, `logging`. 2-security solo da permiso sobre una llave a los agentes de los servicios que cada proyecto declara en `proyectos_ia`, porque los agentes de servicios no activados no existen.

## Orden de aplicación

Las llaves CMEK de 2-security solo pueden dar permisos a agentes de servicio que ya existen, y `ai-sandbox` exige CMEK desde 1-org. Por eso 2-security y 4-ai-platform se aplican dos veces, y 1-org también vuelve a correr para dar a la función de cost-guard sus permisos en la carpeta `equipos`:

1. `0-bootstrap`, `1-org`, `2-security` (con `proyectos_ia` vacío, `cuentas_plan` = `cuentas_plan_por_etapa` de 0-bootstrap y `logging` en `proyectos_perimetro_extra`), `3-networks`.
2. `4-ai-platform` solo con los proyectos: `terraform apply -target=module.proyecto`. Crea los proyectos y sus agentes de servicio.
3. `2-security` otra vez, con `numero` y `servicios_cmek` del output `proyectos` de 4-ai-platform en `proyectos_ia` (`{ numero, servicios }`). Da permisos sobre las llaves y mete los proyectos al perímetro.
4. `4-ai-platform` completo. La vista de costos se crea después, con `crear_vista_costos = true`, cuando la exportación de facturación ya escribió su primera tabla.
5. `1-org` otra vez, con `cuenta_cost_guard` = output `cost_guard.cuenta_funcion` de 4-ai-platform.
6. `5-sandboxes`, pasando su cuenta (`cuentas_por_etapa["5-sandboxes"]`) a 4-ai-platform en `cuenta_sandboxes` antes del paso 4 para que reciba sus permisos sobre los recursos compartidos.

## Outputs por etapa

### 0-bootstrap

`proyecto_semilla`, `bucket_estado`, `cuentas_por_etapa` (etapa => correo de la cuenta que aplica cambios, solo usable desde el environment de la etapa en `main`), `cuentas_plan_por_etapa` (etapa => correo de la cuenta de solo lectura para los plan), `proveedor_wif`.

### 1-org

| Output | Forma |
|---|---|
| `carpetas` | `{ common, ai_sandbox, equipos }` en formato `folders/<id>`; `equipos` está dentro de `ai_sandbox` y guarda los proyectos de los sandboxes |
| `proyectos` | `{ net-hub, logging, security }` => ID de proyecto |
| `numeros_de_proyecto` | mismas llaves => número de proyecto |
| `valores_tags` | `"<llave>/<valor>"` => `tagValues/<id>` |
| `roles_por_perfil` | perfil => lista de roles para los sandboxes |
| `modelos_permitidos` | valores efectivos de la política `vertexai.allowedModels` en `ai-sandbox` |
| `topico_scc`, `bucket_logs_auditoria`, `dataset_facturacion` | IDs |

### 2-security

| Output | Forma |
|---|---|
| `llaves_cmek` | región => servicio => ID de llave |
| `secretos` | nombre => ID del secreto (incluye `vpn-psk`) |
| `access_policy_id`, `perimetro_vpc_sc` | IDs de VPC-SC |
| `politica_firewall` | ID de la política jerárquica de `ai-sandbox` |

### 3-networks

Las dos VPC viven en el proyecto `net-hub`, que es el host de Shared VPC de todos los proyectos de `ai-sandbox`.

| Output | Forma |
|---|---|
| `proyecto_host` | ID del proyecto net-hub |
| `red_hub`, `red_spoke` | `{ nombre, id, self_link }` |
| `subredes` | nombre => `{ id, self_link, region, cidr, rangos_secundarios }`; `rangos_secundarios` es nombre => CIDR |
| `rango_psa` | `{ nombre, cidr }` de Private Service Access en la VPC spoke |
| `rangos_control_plane_gke` | región => CIDR `/28` |
| `bloque_sandboxes` | región => CIDR del que 5-sandboxes saca un `/22` por equipo |
| `ip_psc_apis` | IP del endpoint PSC hacia las APIs de Google |

Subredes que crea: `snet-hub-usc1`, `snet-hub-use4`, `snet-ai-platform-usc1` (con `gke-pods-usc1` y `gke-services-usc1`), `snet-ai-platform-use4` (con `gke-pods-use4` y `gke-services-use4`) y `snet-ai-data-usc1`. Los CIDR salen de [`plan-ip.md`](plan-ip.md).

### 4-ai-platform

| Output | Forma |
|---|---|
| `proyectos` | `{ ai-platform, ai-data }` => `{ id, numero, servicios_cmek }`. `numero` y `servicios_cmek` van a `proyectos_ia` de 2-security |
| `lago_datos` | `{ proyecto, buckets = { raw, curated }, datasets = { curated } }`. La zona raw es solo el bucket |
| `gke` | `{ nombre, region, ubicacion, id }` del clúster con GPU; `ubicacion` es la zona si el clúster es zonal |
| `repositorios` | `{ docker, kfp }` => ID de repositorio de Artifact Registry |
| `urls_repositorios` | `{ docker, kfp }` => URL del repositorio, para imágenes de agentes |
| `vertex` | `{ metadata_store, feature_store, bucket_pipelines, cuenta_pipelines, plantilla_model_armor, piso_model_armor, dataset_registro, prefijo_tabla_registro }`. `feature_store` es `null` mientras no admita CMEK. El registro de peticiones compartido es solo para endpoints de la plataforma; cada sandbox tiene el suyo. TensorBoard es por equipo y lo crea 5-sandboxes; los índices de Vector Search los crea cada equipo por la API REST con CMEK |
| `cost_guard` | `{ topico, funcion, cuenta_funcion }`: tópico al que se conectan los presupuestos y cuenta que 1-org recibe en su segunda pasada |
| `observabilidad` | `{ tablero, alerta_gpu_ociosa, slo, vista_costos }` |

### 5-sandboxes

Lee `teams/*.yaml` y crea un proyecto por archivo dentro de `carpetas.equipos`. Recibe además `proyecto_cuota` (proyecto que paga las llamadas a Budgets, normalmente el semilla), `contacto_cuotas` (correo de contacto para las solicitudes de cuota de GPU), `urls_repositorios` (de 4-ai-platform) y, cuando un equipo ya desplegó, `adjuntos_psc_endpoints` y `adjuntos_psc_vector_search` (equipo => service attachment) para crear el lado consumidor de PSC. Outputs: `sandboxes` (equipo => `{ proyecto, numero, subred, expira, ip_psc_endpoint, ip_psc_vector_search }`).

## Archivo de equipo

```yaml
team: analitica                       # obligatorio, 2 a 13 caracteres [a-z0-9-], sin guion al final; igual al nombre del archivo .yaml
owner_group: gcp-ai-analitica@empresa.com
expires: 2027-03-31                   # obligatorio, fecha futura
monthly_budget_usd: 3000              # obligatorio, entero mayor que 0, en la moneda de la cuenta de facturación
subnet_index: 0                       # obligatorio, único entre equipos, 0 a 31
gpu_quota:                            # opcional; sin aprobación: nvidia-l4 <= 4, nvidia-a100 <= 1
  nvidia-l4: 4
  nvidia-a100: 1
accelerator_approval: ""              # obligatorio si pide nvidia-h100 o tpu
allowed_services: [workbench, vertex-training, vertex-endpoints, vector-search]
data_access: [curated/ventas, curated/clientes_anon]   # solo rutas curated/<carpeta>
data_approval: ""                     # obligatorio si data_access toca un prefijo de sensitive_prefixes (policies/data.yaml)
groups:                               # opcional; perfil => grupos
  cientifico_datos: [gcp-ai-analitica-ds@empresa.com]
  ingeniero_ml: [gcp-ai-analitica-ml@empresa.com]
  revisor: [gcp-ai-analitica-rev@empresa.com]
```

Servicios válidos en `allowed_services`: `workbench`, `vertex-training`, `vertex-endpoints`, `vector-search`, `gke-gpu`, `agents`. `owner_group` recibe el perfil `lider_equipo`.
