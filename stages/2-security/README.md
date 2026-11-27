# 2-security

Controles de seguridad de la landing zone: llaves CMEK, Secret Manager, perímetro de VPC Service Controls y firewall jerárquico de las carpetas `ai-sandbox` y `common`. Las políticas de organización que obligan a usar CMEK viven en `1-org`.

> Igual que el resto del repo, esta etapa **no se despliega**. Solo se valida con `terraform validate` y `terraform test` con `mock_provider`.

## Qué crea

| Archivo | Recursos | Requisito del reto |
|---|---|---|
| `kms.tf` | Un key ring `<prefijo>-cmek` en `us-central1` y otro en `us-east4`, con una llave por servicio (`storage`, `bigquery`, `compute`, `aiplatform`, `artifactregistry`, `pubsub`, `dataflow`, `run`, `secretmanager`, `logging`), rotación cada 90 días | CMEK en todo |
| `kms.tf` | `cryptoKeyEncrypterDecrypter` para los agentes de servicio de cada proyecto de IA sobre la llave de su servicio. La llave `artifactregistry` incluye los agentes de Cloud Functions, Cloud Run y Cloud Storage, porque la función de `cost-guard` compila su imagen en un repositorio con CMEK y Cloud Functions con CMEK exige que esos agentes puedan usar la llave | CMEK en todo |
| `kms.tf` | Rol personalizado `concesorLlaves` (leer llaves y cambiar su política de IAM) en el proyecto `security`, asignado a `sa-5-sandboxes` solo en las llaves que usan los sandboxes (storage, bigquery, compute, aiplatform, artifactregistry, pubsub y run), con una condición que solo le deja dar `cryptoKeyEncrypterDecrypter` | CMEK en los sandboxes sin esperar a esta etapa |
| `kms.tf` | Agente de servicio de Secret Manager del proyecto `security` (`google_project_service_identity`) | CMEK en todo |
| `secrets.tf` | Secretos `<prefijo>-vpn-psk` y `<prefijo>-huggingface-token`, replicados solo en la región principal y cifrados con la llave `secretmanager` | Secret Manager, sin secretos en código |
| `vpc-sc.tf` | Perímetro `<prefijo>_aisbx` con los proyectos security, ai-platform, ai-data, net-hub y logging; restringe Storage, BigQuery, Vertex AI y el resto de `servicios_restringidos`; desde la VPC solo se alcanzan los servicios restringidos y `servicios_accesibles_vpc` (STS, IAM Credentials, OS Login, Resource Manager, Service Usage, streaming de imágenes de GKE y Cloud Trace); desde fuera solo entran las cuentas del pipeline, las cuentas de solo lectura del plan de PR y del drift, el agente de notificaciones de SCC (Pub/Sub en `security`) Cloud Billing con los avisos de presupuesto (Pub/Sub en `ai-platform`, cuando ese proyecto ya está en `proyectos_ia`) y el sink de auditoría de la organización (Cloud Logging en `logging`). La alerta de GPU ociosa no necesita regla porque la publica el agente de Cloud Monitoring de `ai-platform`, dentro del perímetro | Perímetro VPC-SC alrededor de IA y datos, 0 copias fuera del perímetro |
| `firewall.tf` | Política de firewall jerárquica asociada a `ai-sandbox` y a `common` | Firewall jerárquico, salida a Internet solo a dominios permitidos, sin rutas a producción |

Los módulos están en [`modules/kms`](../../modules/kms), [`modules/vpc-sc`](../../modules/vpc-sc) y [`modules/firewall`](../../modules/firewall), cada uno con sus propias pruebas.

### Reglas del firewall jerárquico

| Prioridad | Dirección | Acción | Qué |
|---|---|---|---|
| 100 / 101 | ingreso / egreso | deny | `rangos_produccion` (solo si la lista no está vacía) |
| 200 / 201 | ingreso / egreso | deny | IPs maliciosas conocidas (Threat Intelligence) |
| 1000 / 1001 | ingreso / egreso | goto_next | Rangos internos (Shared VPC y on-premises por HA VPN); los decide el firewall de la VPC |
| 1010 | ingreso | goto_next | IAP (`35.235.240.0/20`) en 22 y 3389 |
| 1020 | ingreso | goto_next | Health checks de Google |
| 1011 | egreso | allow | `restricted.googleapis.com` y `private.googleapis.com` en 443 |
| 1021 | egreso | allow | `dominios_permitidos` (PyPI, Hugging Face, GitHub, Anaconda) en 443 |
| 65000 / 65001 | ingreso / egreso | deny | `0.0.0.0/0` |

La política se crea a nivel organización para poder asociarla a dos carpetas hermanas, y se asocia a las dos porque, con Shared VPC, las VMs de los proyectos de servicio usan redes de `net-hub` y Google evalúa las políticas jerárquicas de los ancestros del proyecto host (`common`), no las del proyecto de servicio. En la VPC del hub no hay VMs: el tráfico de on-premises por HA VPN y el reenvío de DNS hacia los resolvers de on-premises van por rangos internos y quedan delegados (`goto_next`) al firewall de la VPC.

La prioridad identifica a cada regla dentro de la política, así que no puede repetirse ni siquiera entre ingreso y egreso: ingreso usa números pares y egreso el siguiente impar. El módulo `firewall` lo valida.

## Entradas

Los valores vienen de etapas anteriores; ver [`terraform.tfvars.example`](terraform.tfvars.example).

| Variable | De dónde sale |
|---|---|
| `proyecto_seguridad` | Proyecto `security` de la carpeta `common`: salidas `proyectos` y `numeros_de_proyecto` de 1-org |
| `proyectos_ia` | Proyectos `ai-platform` y `ai-data` de la carpeta `ai-sandbox`: nombre => `{ numero, servicios }`, salida `proyectos` de 4-ai-platform (`numero` y `servicios_cmek`). Los crea 4-ai-platform, así que la variable empieza vacía (`{}`) y se llena cuando existen |
| `proyectos_perimetro_extra` | Proyectos `net-hub` y `logging`: salida `numeros_de_proyecto` de 1-org. `logging` entra porque la vista de costos de `ai-platform` lee su dataset `facturacion`, y BigQuery no deja leer desde dentro del perímetro un dataset que está fuera |
| `carpeta_ai_sandbox` | Salida `carpetas.ai_sandbox` de 1-org |
| `carpeta_common` | Salida `carpetas.common` de 1-org (contiene `net-hub`, host de la Shared VPC) |
| `cuentas_pipeline` | Salida `cuentas_por_etapa` de 0-bootstrap |
| `cuentas_plan` | Salida `cuentas_plan_por_etapa` de 0-bootstrap. Entran al perímetro con todos los servicios restringidos porque el módulo `vpc-sc` no filtra por método; lo que las limita es su IAM de solo lectura. Vacío no crea la regla |
| `access_policy_id` | Access policy de la organización; si se deja en `null` se crea una (solo puede haber una por organización) |
| `rangos_ip_corporativos` | IPs públicas de la empresa (CIDR) que reciben un access level y pueden llamar a las APIs del perímetro desde fuera, por ejemplo `kubectl` contra el endpoint DNS de GKE; vacío por defecto, sin access level |
| `vpc_sc_modo_prueba` | `true` deja el perímetro en dry-run; `false` por defecto |
| `rangos_produccion` | Rangos de producción que el firewall bloquea en ambos sentidos; vacío por defecto |
| Resto | `region`, `ubicaciones_kms`, `rotacion_llaves`, `secretos`, `encriptadores_adicionales`, `servicios_restringidos`, `servicios_accesibles_vpc`, `rangos_internos`, `dominios_permitidos`, `owner` y `cost_center` tienen valores por defecto; ver [`variables.tf`](variables.tf) |

## Salidas para otras etapas

- `llaves_cmek`: `llaves_cmek["us-central1"]["storage"]`, etc. Las etapas 3 a 5 deben usarlas en buckets, datasets, discos, Workbench, Vertex AI y Artifact Registry; la política de organización rechaza cualquier recurso de esos servicios sin CMEK.
- `secretos`: 3-networks lee la PSK de la VPN con `google_secret_manager_secret_version` (la cuenta `sa-3-networks` debe estar en `lectores`).
- Las llaves de cada sandbox: 5-sandboxes da a los agentes de cada proyecto `aisbx-<equipo>` `cryptoKeyEncrypterDecrypter` sobre las llaves que usa, con el rol `concesorLlaves`. Así un equipo nuevo solo necesita su YAML y no hay que volver a aplicar esta etapa. `sa-5-sandboxes` no es administrador de KMS: no puede crear, rotar ni destruir llaves, ni tocar las llaves `secretmanager`, `logging` y `dataflow`. Para crear el rol, `sa-2-security` tiene `roles/iam.roleAdmin` en `security` (lo da 1-org).
- `perimetro_vpc_sc`: 5-sandboxes agrega cada proyecto `aisbx-<equipo>` con `google_access_context_manager_service_perimeter_resource`. El perímetro ignora cambios en su lista de recursos para que esas altas no generen drift aquí.

## Cómo probar

```bash
cd stages/2-security
terraform init -backend=false
terraform validate
terraform test          # 30 passed, 0 failed
```

Y los módulos:

```bash
cd modules/kms && terraform init -backend=false && terraform test       # 6 passed
cd modules/vpc-sc && terraform init -backend=false && terraform test    # 8 passed
cd modules/firewall && terraform init -backend=false && terraform test  # 5 passed
```

El backend es GCS con prefijo `2-security`, el mismo que permite la condición IAM de `sa-2-security` en el bucket de estado. El bucket se pasa al iniciar: `terraform init -backend-config="bucket=redesaura-tfstate"`.

## Decisiones y supuestos

El documento del reto no es consistente en algunos puntos; esto es lo que se asumió (resumen en el [ADR 0003](../../docs/adr/0003-controles-de-seguridad.md)):

- **Firewall jerárquico en 2-security.** La tabla de componentes lo pone en el dominio de Seguridad (módulo `firewall`), aunque el diagrama lo dibuja en el hub de red. Se dejó aquí; 3-networks solo administra las reglas de firewall de cada VPC. Por eso la cuenta `sa-2-security` tiene `roles/compute.orgFirewallPolicyAdmin` (crear la política y sus reglas) y `roles/compute.orgSecurityResourceAdmin` (asociarla a las carpetas) en 0-bootstrap.
- **Políticas de CMEK en 1-org.** `gcp.restrictNonCmekServices` y `gcp.restrictCmekCryptoKeyProjects` sobre `ai-sandbox` se definen en 1-org, que ya conoce el proyecto `security` porque lo crea (ver ADR 0002). Esta etapa no las repite: dos estados administrando la misma política chocarían al aplicar. Por eso `sa-2-security` no necesita `roles/orgpolicy.policyAdmin`.
- **Proyectos de otras etapas.** `security`, `net-hub` y `logging` los crea 1-org; `ai-platform` y `ai-data`, 4-ai-platform. Esta etapa solo recibe sus IDs y números. Como corre antes que 4-ai-platform, primero se aplica con `proyectos_ia = {}` (llaves, secretos, perímetro con `security`, `net-hub` y `logging`, firewall) y se vuelve a aplicar con los números de `ai-platform` y `ai-data` cuando existen.
- **Valores de los secretos fuera de Terraform.** Se crean los secretos vacíos y el valor se agrega con `gcloud secrets versions add`, para que no quede ni en el código ni en el estado.
- **Agentes de servicio.** Los correos de los agentes se arman con el número de proyecto. Muchos agentes no existen al habilitar la API sino hasta el primer uso, y IAM rechaza un miembro inexistente. Para el agente de Secret Manager del proyecto `security` esta etapa lo crea con `google_project_service_identity` (google-beta) antes de los permisos de KMS y los secretos. Los agentes de los proyectos de IA los debe crear 4-ai-platform de la misma forma antes de que se llene `proyectos_ia`. Por eso cada proyecto de `proyectos_ia` trae `servicios`, las llaves cuyos agentes existen en él (`storage`, `bigquery`, `compute`, `aiplatform`, `artifactregistry`, `pubsub`, `dataflow`, `run`), y solo esos agentes reciben permisos; `ai-data`, por ejemplo, solo lista `storage` y `bigquery`. `compute` incluye los agentes de Compute Engine, GKE y Notebooks, así que exige esas tres APIs activas. Cualquier otro nombre falla la validación.
- **Llave `run`.** Los agentes de `modules/agents` corren en Cloud Run con CMEK, y su agente de servicio (`service-<número>@serverless-robot-prod.iam.gserviceaccount.com`) recibe permisos sobre la llave `run` cuando el proyecto lista `run` en `servicios` (o por `encriptadores_adicionales`). 1-org no incluye `run.googleapis.com` en `gcp.restrictNonCmekServices`, así que la política no lo obliga: el cifrado lo pone el módulo.
- **Segunda región de KMS.** Una llave CMEK debe estar en la misma región que el recurso, y `us-east4` es la región alterna para GPU, por eso hay key ring en ambas.
- **Enforced por defecto.** El criterio de aceptación pide que copiar datos fuera del perímetro falle. Para un primer despliegue real conviene `vpc_sc_modo_prueba = true`, revisar las violaciones en los logs y después pasarlo a `false`.
- **Costo de NGFW.** Las reglas con FQDN y Threat Intelligence requieren Cloud NGFW Standard, que se cobra por GB inspeccionado. No aplica mientras no se despliegue.
