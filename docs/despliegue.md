# Despliegue

Cómo pasar de una organización vacía de Google Cloud al primer sandbox de un equipo.

> **Primer despliegue real: noviembre de 2026, en una cuenta de free trial.** Antes de eso todo se validó solo con `terraform fmt`, `validate`, `test` con `mock_provider`, tflint, checkov, `opa test` y pytest. El primer despliegue se hizo en una organización sin Cloud Identity y con una cuenta de facturación de free trial, que no permite GPU y solo admite 5 proyectos, así que usó los interruptores de la sección [Despliegue en una cuenta de free trial](#despliegue-en-una-cuenta-de-free-trial). Lo que se encontró en el camino está en [`decisions.md`](../decisions.md).

## Requisitos

- Una organización de Google Cloud con Cloud Identity o Google Workspace.
- Una cuenta de facturación que pertenezca a la organización. Si es de otra organización, `roles/billing.user` se tiene que dar directo sobre la cuenta de facturación y no en la organización (ver `decisions.md`).
- Los grupos de Cloud Identity, creados a mano:
  - `plataforma`, `seguridad`, `auditoria` y `facturacion` (variable `grupos` de [1-org](../stages/1-org/README.md#quién-puede-hacer-qué));
  - por cada equipo, `owner_group` y uno por perfil (`cientifico_datos`, `ingeniero_ml`, `revisor`);
  - los grupos de `grupos_gke` si alguien va a usar `kubectl` en el clúster compartido.
- Terraform 1.9.x (el CI usa 1.9.8). El código acepta `>= 1.9.0, < 2.0.0`.
- `gcloud` con sesión de una persona con `roles/resourcemanager.organizationAdmin`, `roles/resourcemanager.folderCreator` y `roles/resourcemanager.projectCreator` en la organización, y `roles/billing.admin` en la cuenta de facturación. Esa persona aplica `0-bootstrap` a mano; el pipeline nunca lo aplica.
- Security Command Center nivel Standard activado en la organización (consola, antes de `1-org`).

## Orden de aplicación

Las etapas se pasan valores por variables, no por `terraform_remote_state`. Cada etapa trae un `terraform.tfvars.example` que dice de qué output sale cada valor; se copia a `terraform.tfvars` y se llena con los outputs de las etapas anteriores (`terraform output -json`). El orden completo y por qué hay segundas pasadas está en el [contrato entre etapas](contratos-entre-etapas.md#orden-de-aplicación).

| Paso | Etapa | Qué cambia en sus variables |
|---|---|---|
| 1 | `0-bootstrap` | Valores de la organización |
| 2 | `1-org` | `cuentas_pipeline` = `cuentas_por_etapa` de 0-bootstrap; `cuenta_cost_guard = null` |
| 3 | `2-security` | `proyectos_ia = {}`; `vpc_sc_modo_prueba = true` para el primer despliegue |
| 4 | `3-networks` | `habilitar_vpn = false` mientras no haya IP on-premises |
| 5 | `4-ai-platform`, solo proyectos | `cuenta_sandboxes` = `cuentas_por_etapa["5-sandboxes"]`; `terraform apply -target=module.proyecto` |
| 6 | `2-security`, segunda pasada | `proyectos_ia` con `numero` y `servicios_cmek` del output `proyectos` de 4-ai-platform |
| 7 | `4-ai-platform` completo | Igual que en el paso 5, sin `-target` |
| 8 | `1-org`, segunda pasada | `cuenta_cost_guard` = `cost_guard.cuenta_funcion` de 4-ai-platform |
| 9 | `5-sandboxes` | Outputs de 0-bootstrap a 4-ai-platform y los archivos de `teams/` |

Sin el paso 6, el paso 7 falla porque los agentes de servicio no pueden usar las llaves CMEK. Sin el paso 8, la función de `cost-guard` recibe los avisos de presupuesto pero no puede apagar nada.

### 0-bootstrap

```bash
cd stages/0-bootstrap
cp terraform.tfvars.example terraform.tfvars   # org_id, billing_account, prefijo_empresa, region, github_org, github_repo
terraform init
terraform apply
terraform output -json
```

Crea la carpeta `bootstrap`, el proyecto semilla `<prefijo>-seed`, el bucket de estado `<prefijo>-tfstate` con CMEK, una cuenta que aplica y una de solo lectura por etapa, y el proveedor de Workload Identity Federation para GitHub. Esta etapa no tiene backend remoto: su estado queda en `terraform.tfstate` de la máquina de quien la aplica. Guárdalo en un lugar seguro, porque lo necesitas para cualquier cambio futuro a las cuentas o al proveedor WIF.

### Aplicar una etapa a mano

El primer despliegue se hace a mano, porque el flujo de apply no sabe hacer el `-target` del paso 5 ni las segundas pasadas (cambiar una variable `TFVARS_*` no dispara el apply). Cada etapa se aplica con su propia cuenta por impersonación, para que los permisos sean los mismos que tendrá el pipeline:

```bash
gcloud iam service-accounts add-iam-policy-binding sa-1-org@<prefijo>-seed.iam.gserviceaccount.com \
  --project <prefijo>-seed --member user:<tu correo> --role roles/iam.serviceAccountTokenCreator

cd stages/1-org
export GOOGLE_IMPERSONATE_SERVICE_ACCOUNT=sa-1-org@<prefijo>-seed.iam.gserviceaccount.com
terraform init -backend-config="bucket=<prefijo>-tfstate"
terraform plan -out=tfplan
terraform apply tfplan
```

Lo mismo con `sa-2-security`, `sa-3-networks`, `sa-4-ai-platform` y `sa-5-sandboxes`. Cuando el pipeline ya funcione, quita esos `serviceAccountTokenCreator`: después del primer despliegue los cambios entran solo por pull request.

### De dónde sale cada valor

| Etapa | Valores | Origen |
|---|---|---|
| `0-bootstrap` | `org_id`, `billing_account`, `github_org`, `github_repo` | `gcloud organizations list`, `gcloud billing accounts list`, el repositorio |
| `1-org` | `dominio`, `grupos`, `ids_cliente_permitidos` | Cloud Identity (`gcloud organizations describe` da el ID de cliente) |
| `1-org` | `cuentas_pipeline` | `cuentas_por_etapa` de 0-bootstrap |
| `2-security` | `proyecto_seguridad`, `proyectos_perimetro_extra`, `carpeta_ai_sandbox`, `carpeta_common` | `proyectos`, `numeros_de_proyecto` y `carpetas` de 1-org |
| `2-security` | `access_policy_id` | `gcloud access-context-manager policies list --organization <id>`; `null` crea una (solo puede haber una por organización) |
| `2-security` | `rangos_ip_corporativos` | IP públicas de la oficina que pueden llamar a las APIs del perímetro |
| `3-networks` | `proyecto_host` | `proyectos["net-hub"]` de 1-org |
| `3-networks` | `ips_peer_vpn`, `secreto_psk_vpn`, `dominio_onprem`, `resolutores_onprem` | Equipo de red on-premises; `secretos["vpn-psk"]` de 2-security |
| `4-ai-platform` | `carpeta_ai_sandbox`, `valores_tags`, `dataset_facturacion` | 1-org |
| `4-ai-platform` | `llaves_cmek` | 2-security |
| `4-ai-platform` | `proyecto_host`, `red_spoke`, `subredes`, `rangos_control_plane_gke`, `bloque_sandboxes` | 3-networks |
| `5-sandboxes` | `proyecto_cuota` | `proyecto_semilla` de 0-bootstrap |
| `5-sandboxes` | `carpeta_equipos`, `roles_por_perfil` | 1-org |
| `5-sandboxes` | `llaves_cmek`, `perimetro_vpc_sc`, `vpc_sc_modo_prueba` | 2-security (`vpc_sc_modo_prueba` igual al de 2-security) |
| `5-sandboxes` | `proyecto_host`, `red_spoke`, `bloque_sandboxes` | 3-networks |
| `5-sandboxes` | `proyecto_ai_platform`, `lago_datos`, `repositorios`, `cost_guard` | 4-ai-platform |

El detalle de cada variable está en el README de cada etapa: [1-org](../stages/1-org/README.md), [2-security](../stages/2-security/README.md#entradas), [3-networks](../stages/3-networks/README.md), [4-ai-platform](../stages/4-ai-platform/README.md#entradas) y [5-sandboxes](../stages/5-sandboxes/README.md#entradas).

## Pasos manuales

Cosas que Terraform no hace y que hay que hacer en la consola o con `gcloud`:

- **Antes de 1-org:** crear los grupos y activar Security Command Center Standard.
- **Después de 1-org:** en la consola de Billing, apuntar la exportación estándar de costos al dataset `facturacion` del proyecto `<prefijo>-logging`. Sin eso la vista `costo_por_equipo` de 4-ai-platform no tiene datos.
- **Después de 2-security:** cargar el valor de los secretos, que Terraform crea vacíos:
  ```bash
  gcloud secrets versions add <prefijo>-vpn-psk --project <prefijo>-security --data-file=-
  gcloud secrets versions add <prefijo>-huggingface-token --project <prefijo>-security --data-file=-
  ```
- **VPC-SC:** dejar el perímetro en dry-run (`vpc_sc_modo_prueba = true` en 2-security y 5-sandboxes) hasta revisar las violaciones en los logs, y después pasarlo a `false`. Ver [el runbook](runbooks.md#violación-de-vpc-sc-en-los-logs).
- **HA VPN:** cuando el equipo de red dé las dos IP públicas del gateway on-premises, cargar la PSK (arriba), y en 3-networks poner `habilitar_vpn = true`, `ips_peer_vpn` y `secreto_psk_vpn`. ASN y rangos BGP en [3-networks](../stages/3-networks/README.md#vpn).
- **Zonas de L4:** confirmar con `gcloud compute accelerator-types list --filter="name=nvidia-l4"` que las zonas fijas del pool `l4` de 4-ai-platform siguen teniendo L4.
- **Imagen de CUDA:** copiar `nvidia/cuda:12.4.1-base-ubuntu22.04` al repositorio `<prefijo>-mlops-docker` antes de correr el [primer trabajo con GPU](../stages/4-ai-platform/README.md#primer-trabajo-con-gpu).
- **Cuotas de H100 y TPU:** se piden a Google con anticipación desde Cloud Quotas en la consola, por proyecto y región. Ver [el runbook de cuotas](runbooks.md#solicitud-de-cuota-de-gpu).
- **Registro de peticiones:** después del primer endpoint con registro, revisar que la tabla que crea Vertex AI esté particionada por día. Si no, agregar una consulta programada que borre filas de más de 90 días (ver `decisions.md`).

## Despliegue en una cuenta de free trial

Una cuenta de free trial no le cobra nada a la tarjeta, pero no permite GPU ni TPU, deja encender máximo 8 vCPU a la vez y solo liga 5 proyectos a la facturación. El diseño completo necesita 8 proyectos, así que el despliegue de noviembre de 2026 usó estos valores en los `terraform.tfvars` (que no se suben al repositorio):

| Etapa | Variable | Valor | Por qué |
|---|---|---|---|
| `0-bootstrap` | `facturacion_en_organizacion` | `false` | La cuenta de facturación no es de la organización |
| `1-org` | `grupos` | `user:<correo>` en las cuatro | La organización no tiene Cloud Identity |
| `1-org` | `proyecto_logging_separado` | `false` | Logging vive en security (un proyecto menos) |
| `1-org`, `4-ai-platform` | `politica_borrado_proyectos` | `"DELETE"` | `terraform destroy` puede borrar los proyectos al terminar |
| `1-org`, `2-security` | `habilitar_scc` | `false` hasta activar SCC | Antes de activarlo no existe su agente |
| `2-security` | `numero_proyecto_logging` | número de security | La regla del sink de auditoría apunta ahí |
| `4-ai-platform` | `proyecto_datos_separado` | `false` | El lago de datos y DLP viven en ai-platform |
| `4-ai-platform` | `zona_gke`, `pool_sistema_gke` | `"us-central1-a"`, `{ machine_type = "e2-standard-2", max = 1 }` | Clúster zonal en el nivel gratuito de GKE y dentro de 8 vCPU |
| `5-sandboxes` | `miembro_unico_equipos` | `user:<correo>` | Sin grupos; los YAML públicos no llevan el correo |
| `5-sandboxes` | `solicitar_cuotas_gpu` | `false` | El free trial no puede pedir cuota de GPU |
| `5-sandboxes` | `maquina_workbench`, `disco_datos_workbench_gb` | `"e2-standard-2"`, `20` | Dentro de 8 vCPU y con menos disco cobrado |

Solo cabe un sandbox: `riesgos.yaml` está en `teams/inactivos/`. Además, en una organización nueva hay que importar a 1-org las seis políticas que Google trae por defecto (ver `decisions.md`, "New organizations come with default policies"), y la persona que aplica 0-bootstrap necesita `roles/resourcemanager.folderCreator`, que el administrador de la organización no trae.

## GitHub

Mientras `GCP_HABILITADO` no sea `true`, los pull requests solo corren los checks estáticos, las políticas y los avisos de vencimiento. Todo lo de esta sección se configura antes de encender esa variable.

### Equipos y CODEOWNERS

- Equipo `@redesAura/plataforma` con permiso de escritura en el repositorio (ya existe).
- Un equipo `@redesAura/lider-<equipo>` por cada equipo, también con escritura, y su línea en [`.github/CODEOWNERS`](../.github/CODEOWNERS). Ver [el runbook de alta](runbooks.md#alta-de-un-líder-de-equipo).

### Protección de main

Hoy `main` tiene un ruleset que exige pull request, no deja borrar la rama ni hacer force push, y pide un solo check (`checks (stages/0-bootstrap)`), sin aprobaciones. Para el despliegue hay que ampliarlo:

- Revisión de los code owners obligatoria.
- Dos aprobaciones de plataforma para la base; en los PR de un archivo de equipo, una de ellas es la del líder. El detalle está en [`teams/README.md`](../stages/5-sandboxes/teams/README.md#aprobaciones-en-github).
- Checks obligatorios de `terraform-ci`: un `checks (<directorio>)` por cada directorio de la matriz, `funcion-cost-guard`, `checkov` y `policies`. Los checks de `terraform-plan` no se pueden marcar como obligatorios tal cual: ese flujo solo corre cuando cambian `stages/` o `modules/`, y GitHub deja esperando para siempre a un PR que no lo dispara.
- En Settings > Actions, permitir que GitHub Actions cree pull requests (lo usa el borrado de sandboxes vencidos).

### Environments

Workload Identity Federation solo entrega una cuenta de GCP a un job que corre en un environment, y GitHub aplica las reglas del environment aunque un PR edite los workflows.

| Environment | Ramas | Aprobadores | Lo usa |
|---|---|---|---|
| `plan` | (no se puede limitar) | Plataforma | Plan de cada PR, con las cuentas de solo lectura |
| `drift` | Solo `main` | Ninguno | Detección de drift diaria |
| `1-org`, `2-security`, `3-networks`, `4-ai-platform` | Solo `main` | Plataforma | Apply después del merge |
| `5-sandboxes` | Solo `main` | Opcional (el líder ya aprobó el PR) | Apply de los sandboxes |

`plan` tiene que existir con aprobadores antes de encender el pipeline: si no existe, GitHub lo crea sin protección la primera vez que un job lo pide.

### Variables y secretos

En Settings > Secrets and variables > Actions:

| Nombre | Tipo | Valor |
|---|---|---|
| `WIF_PROVIDER` | Variable | `proveedor_wif` de 0-bootstrap |
| `CUENTAS_POR_ETAPA` | Variable | `terraform output -json cuentas_por_etapa` de 0-bootstrap |
| `CUENTAS_PLAN_POR_ETAPA` | Variable | `terraform output -json cuentas_plan_por_etapa` de 0-bootstrap |
| `TF_STATE_BUCKET` | Variable | `bucket_estado` de 0-bootstrap |
| `TFVARS_1_ORG` ... `TFVARS_5_SANDBOXES` | Variable | Contenido completo del `terraform.tfvars` de cada etapa, ya con las segundas pasadas |
| `INFRACOST_API_KEY` | Secreto | Llave de Infracost; sin ella el plan sale sin estimación de costo y no se revisa costo contra presupuesto |
| `PR_TOKEN` | Secreto, opcional | Token de una GitHub App con permiso de contenido y PR, para que los PR de borrado disparen los checks |
| `GCP_HABILITADO` | Variable | `true`, al final |

Los flujos están descritos en la cabecera de cada archivo de [`.github/workflows/`](../.github/workflows/).

### Encender el pipeline

Con todo lo anterior listo, se crea `GCP_HABILITADO = true`. Desde ese momento:

- cada PR que toca `stages/` o `modules/` espera la aprobación de `plan` y después corre el plan de las etapas afectadas con su estimación de costo;
- cada merge a `main` aplica, en orden, las etapas afectadas, cada una con la aprobación de su environment;
- todos los días a las 13:00 UTC corre el drift de cada etapa y el borrado de sandboxes vencidos.

## Primer sandbox

Con la plataforma desplegada, el primer equipo pide su sandbox con un PR, igual que todos los demás: [guía para equipos](guia-equipos.md). Para probar el clúster de GPU sin esperar a un equipo, plataforma puede correr el [job de `nvidia-smi`](../stages/4-ai-platform/README.md#primer-trabajo-con-gpu).
