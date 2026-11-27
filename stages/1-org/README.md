# 1-org

Esta etapa monta la estructura de la organización: las carpetas, los proyectos compartidos, las políticas de organización, los logs de auditoría, Security Command Center, los tags y los permisos de los grupos. Todo lo que viene después (redes, seguridad, la plataforma de IA y los sandboxes) se apoya en lo que se crea aquí.

Se aplica con la cuenta `sa-1-org` que crea `0-bootstrap`, y el estado vive en `gs://redesaura-tfstate/1-org/`. El bucket se pasa al iniciar, igual que en `2-security`: `terraform init -backend-config="bucket=redesaura-tfstate"`.

## La jerarquía

```
organización
├── bootstrap/     redesaura-seed (de 0-bootstrap)
├── common/        redesaura-net-hub, redesaura-logging, redesaura-security
└── ai-sandbox/    ai-platform, ai-data
    └── equipos/   los aisbx-<equipo>
```

Los tres proyectos de `common` se crean aquí, vacíos y con las APIs ya activadas, para que las siguientes etapas solo tengan que llenarlos:

- `redesaura-net-hub`: la Shared VPC, Cloud NAT, DNS y la VPN. Lo usa `3-networks`.
- `redesaura-logging`: el bucket de auditoría y el dataset de facturación. Los usa esta misma etapa.
- `redesaura-security`: KMS, Secret Manager, VPC-SC y el tópico de SCC. Lo usa `2-security` (y esta etapa, para el tópico).

Los proyectos de `ai-sandbox` no se crean aquí: `ai-platform` y `ai-data` salen de `4-ai-platform`, y los de cada equipo, de `5-sandboxes` dentro de la subcarpeta `equipos` (salida `carpetas.equipos`). `5-sandboxes` solo puede crear y borrar proyectos en `equipos`, así que no puede borrar `ai-platform` ni `ai-data`. `equipos` hereda las políticas de organización y el firewall jerárquico de `ai-sandbox`, así que no tiene reglas propias.

## Políticas de organización

La idea general es cerrar por defecto lo que suele salir mal en una organización nueva. A nivel organización:

- Solo se pueden crear recursos en `us-central1` y `us-east4`.
- No hay llaves de cuentas de servicio; el pipeline entra con Workload Identity Federation.
- Las cuentas de servicio default ya no reciben Editor automáticamente.
- Ninguna VM ni Cloud SQL puede tener IP pública, y los proyectos nuevos nacen sin la red default.
- Compute queda endurecido: OS Login obligatorio, sin puerto serial, sin virtualización anidada, sin IPv6 externa y forwarding solo interno.
- Los buckets usan acceso uniforme y nunca pueden ser públicos.
- Los contactos esenciales, y si se define `ids_cliente_permitidos`, cualquier identidad en IAM, tienen que ser del dominio de la empresa.

La carpeta `ai-sandbox` tiene cuatro reglas extra, porque ahí es donde los equipos trabajan con datos:

- Vertex AI, BigQuery, Storage, discos, GKE, Workbench, Artifact Registry, Pub/Sub, Dataflow y Secret Manager solo aceptan recursos cifrados con CMEK. La lista (`servicios_cmek_obligatorio`) coincide con las llaves que crea `2-security`.
- Esas llaves solo pueden venir de `redesaura-security`.
- Los proyectos solo pueden conectarse a una Shared VPC de `common` o de `ai-sandbox`, nunca a una red de producción.
- Solo se pueden usar los modelos de Model Garden de `allowed_models` (por defecto `gemini`, `gemma` y `llama`, más los de embeddings que usa Vector Search), con la política `vertexai.allowedModels` del módulo [`vertex-models`](../../modules/vertex-models). Agregar un modelo pide revisión de licencia y de seguridad.

La lista completa de constraints está en [`org_policies.tf`](org_policies.tf).

## Logs y SCC

Se activan los logs de auditoría Admin Read en todos los servicios, y Data Read y Data Write solo en los que guardan datos sensibles (Vertex AI, BigQuery, Cloud Storage, KMS y Secret Manager; variable `servicios_auditoria_datos`), porque en todos los servicios el volumen de logs dispara el costo. Un sink a nivel organización junta auditoría, VPC Flow Logs, firewall y consultas DNS de todos los proyectos en el bucket `auditoria-org` del proyecto de logging, con Log Analytics y 400 días de retención.

En el mismo proyecto queda el dataset `facturacion`, que es de donde lee la vista de costos de `4-ai-platform` (módulo `observability`).

Los hallazgos activos de Security Command Center se publican en el tópico `scc-hallazgos` del proyecto de seguridad.

## Quién puede hacer qué

Los grupos de Cloud Identity se crean a mano y se pasan en la variable `grupos`:

- **plataforma** puede ver la organización, las políticas, el IAM y los logs, pero no toca los datos de los equipos. Los cambios a la base se hacen solo desde el pipeline.
- **seguridad** tiene revisor de seguridad, SCC en lectura y acceso a los logs de data access.
- **auditoria** puede leer y consultar los logs del proyecto de logging.
- **facturacion** puede ver la facturación y el dataset `facturacion`.

Las cuentas del pipeline (`cuentas_pipeline`, salida de `0-bootstrap`) reciben aquí los roles que solo necesitan sobre un proyecto de `common` o sobre `ai-sandbox`, en lugar de tenerlos en toda la organización:

| Cuenta | Dónde | Roles |
|---|---|---|
| `sa-2-security` | `security` | Cloud KMS, Secret Manager, Service Usage y `iam.roleAdmin` (el rol personalizado con el que `5-sandboxes` da acceso a las llaves) |
| `sa-3-networks` | `net-hub` | Red, firewall, Cloud DNS, Network Connectivity Center y Service Networking |
| `sa-4-ai-platform` | `ai-sandbox` | Crear proyectos y administrar el piso de Model Armor |
| `sa-4-ai-platform` | `net-hub` | Dar solo `container.hostServiceAgentUser` (agente de GKE de `ai-platform`) |
| `sa-4-ai-platform` | tag `sensibilidad` | Usar la tag en buckets y datasets |
| `sa-4-ai-platform` | dataset `facturacion` | Leer la exportación de facturación (`bigquery.dataViewer`) para crear la vista de costos |
| `sa-5-sandboxes` | `ai-sandbox/equipos` | Crear y borrar proyectos (los sandboxes vencidos se borran) |
| `sa-5-sandboxes` | `net-hub` | Rol personalizado `redSandboxes`: crear, cambiar y borrar subredes y reglas de firewall, nada más (no rutas, no la VPC, no IAM). Rol personalizado `iamSubredesSandboxes`: cambiar el IAM de las subredes, con una condición que solo deja dar `compute.networkUser` y solo en subredes `<prefijo>-aisbx-*`. No administra IAM de `net-hub`: da `compute.networkUser` solo en la subred de cada equipo |

El rol `redSandboxes` vale para todas las subredes y reglas de `net-hub`, no solo las de los equipos: las condiciones de IAM por nombre de recurso no son confiables en Compute Engine porque no todas sus llamadas traen el nombre. En `net-hub`, la administración de IAM de `sa-4-ai-platform` va con una condición (`modifiedGrantsByRole`) que solo deja dar ese rol, así que no puede darse más permisos sobre el host de la Shared VPC.

La cuenta de la función de `cost-guard` (`cuenta_cost_guard`, salida `cost_guard.cuenta_funcion` de `4-ai-platform`) recibe en la carpeta `equipos` el rol personalizado de organización `apagadoCostGuard`, con solo lo que llama la función: listar, leer y detener VM, TPU VM e instancias de Workbench, cambiar el autoescalado y el tamaño de los node pools, retirar modelos de los endpoints de Vertex AI y cancelar sus custom jobs, ajustes de hiperparámetros y pipelines en curso. Así apaga GPU, TPU, Workbench, node pools, endpoints y entrenamientos de cualquier sandbox que pase su presupuesto, pero no puede borrar nada, y como el rol no está en `ai-sandbox`, un aviso falso nunca apaga `ai-platform` ni `ai-data`. Para crear ese rol, `sa-1-org` tiene `roles/iam.organizationRoleAdmin` en la organización (0-bootstrap).

Los permisos dentro de cada sandbox (científico de datos, ingeniero ML, líder de equipo y revisor) se definen aquí en el output `roles_por_perfil`, pero los asigna `5-sandboxes`. Ningún perfil puede modificar IAM ni crear redes, ni tiene `iam.serviceAccountUser` sobre el proyecto (dejaría actuar como cualquier cuenta del sandbox, incluida la del agente): `5-sandboxes` lo da solo sobre las cuentas de Workbench y de entrenamiento del equipo.

## Tags

Hay dos tags. `entorno` (`common` o `ai-sandbox`) se pone en cada carpeta y sirve para escribir condiciones de IAM y de políticas. `sensibilidad` (`baja`, `media`, `alta`) es para clasificar los datasets y buckets del `data-lake`.

## Cómo aplicarla

Antes de correr Terraform hay que:

1. Crear los grupos de Cloud Identity.
2. Activar Security Command Center (nivel Standard) en la organización.

Luego copia [`terraform.tfvars.example`](terraform.tfvars.example) a `terraform.tfvars` y llena al menos `org_id`, `billing_account`, `prefijo_empresa`, `dominio` y `grupos`. El resto tiene defaults razonables; revisa [`variables.tf`](variables.tf) si necesitas cambiar algo.

Después del primer apply, falta un paso manual: en la consola de Billing, apuntar la exportación de facturación al dataset `facturacion`. Cuando Google escribe la primera exportación, `4-ai-platform` se vuelve a aplicar con `crear_vista_costos = true` para crear la vista de costos.

### Segunda pasada

La cuenta de `cost-guard` la crea `4-ai-platform`, que se aplica después de esta etapa. Por eso `1-org` se aplica dos veces, igual que `2-security`: la primera con `cuenta_cost_guard = null` y la segunda, después de `4-ai-platform`, con el valor de su salida `cost_guard.cuenta_funcion`. Sin la segunda pasada, la función recibe los avisos pero no puede apagar nada en los sandboxes.

Para validar sin tocar GCP:

```bash
cd stages/1-org
terraform init -backend=false
terraform validate
terraform test
```

Las pruebas usan `mock_provider`, así que corren sin credenciales.

## Cosas que no están aquí (a propósito)

- **CMEK en `common`.** El bucket de logs, el dataset de facturación y el tópico de SCC se crean antes que las llaves de `2-security`, así que por ahora usan cifrado de Google. Se pueden migrar a CMEK después.
- **VPC Service Controls y firewall jerárquico.** El perímetro y la política de firewall jerárquica de `ai-sandbox` los crea `2-security`; `3-networks` solo administra las reglas de cada VPC.

## Salidas para otras etapas

- `carpetas`: `2-security` usa `carpetas.ai_sandbox` como `carpeta_ai_sandbox`, y `5-sandboxes` debe crear los proyectos de los equipos en `carpetas.equipos`.
- `proyectos` y `numeros_de_proyecto`: `2-security` arma `proyecto_seguridad` con el id y el número de `security`, y pasa el número de `net-hub` en `proyectos_perimetro_extra`.
- `roles_por_perfil`: lo usa `5-sandboxes`.

El razonamiento detrás de la jerarquía y las políticas está en el [ADR 0002](../../docs/adr/0002-jerarquia-y-politicas-de-organizacion.md). Parte del código está adaptado de [terraform-example-foundation](https://github.com/terraform-google-modules/terraform-example-foundation) (ver [la licencia](LICENSE-terraform-example-foundation.txt)).
