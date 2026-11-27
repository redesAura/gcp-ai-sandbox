# 5-sandboxes

La fábrica de sandboxes. Cada archivo `teams/<equipo>.yaml` es un proyecto `<prefijo>-aisbx-<equipo>` con su red, sus llaves, su presupuesto, sus permisos y los servicios que pidió. Agregar un archivo crea el sandbox; borrarlo lo destruye.

Se aplica con la cuenta `sa-5-sandboxes` que crea `0-bootstrap`, y el estado vive en `gs://<bucket>/5-sandboxes/`: `terraform init -backend-config="bucket=redesaura-tfstate"`. Es la última etapa del orden de aplicación de [`docs/contratos-entre-etapas.md`](../../docs/contratos-entre-etapas.md).

## Cómo pide un equipo su sandbox

Con un PR que agrega su archivo en `teams/`. El paso a paso, quién aprueba y los límites están en [`teams/README.md`](teams/README.md); el formato, en el [contrato](../../docs/contratos-entre-etapas.md#archivo-de-equipo). Las políticas de `policies/` revisan el archivo en el PR y esta etapa lo vuelve a validar antes de aplicar (`terraform_data.archivo_equipo`): campos obligatorios, `team` igual al nombre del archivo (`^[a-z][a-z0-9-]{0,11}[a-z0-9]$`), `owner_group` como correo en minúsculas, fecha `AAAA-MM-DD`, presupuesto entero mayor que 0, `subnet_index` de 0 a 31 y sin repetir, servicios y perfiles válidos, `data_access` solo con rutas `curated/<carpeta>` y la cuota de TPU como tamaño de v5e. Solo se leen archivos `.yaml`. La aprobación de datos sensibles (`data_approval` contra `sensitive_prefixes`) solo la revisa la política; la etapa acepta el campo. Los modelos de `models` son informativos: los hace cumplir la política de organización que aplica 1-org.

## Qué se crea por equipo

Todo con `for_each` por nombre de equipo, así que cada dirección lleva `["<equipo>"]` (lo usa la revisión de costo contra presupuesto del pipeline).

| Pieza | Detalle |
|---|---|
| Proyecto | `<prefijo>-aisbx-<equipo>` en la carpeta `equipos` de `ai-sandbox`, con `deletion_policy = DELETE`, conectado a la Shared VPC de `net-hub` y con las etiquetas `team`, `owner` (parte local de `owner_group`), `cost_center`, `expires` y `managed_by` |
| APIs | Siempre compute, iam, logging, monitoring, cloudquotas, aiplatform, modelarmor, storage y bigquery; notebooks con `workbench`, run con `agents` y tpu con cuota de TPU aprobada |
| Cuotas de GPU | `gpu_quota` sin `tpu`, bajo demanda y Spot, en la región, más la cuota global `GPUS-ALL-REGIONS` con la suma bajo demanda; `contacto_cuotas` es el correo de plataforma que Cloud Quotas exige |
| Subred | `<prefijo>-aisbx-<equipo>-snet-<región>` en la spoke: el `/22` número `subnet_index` de `bloque_sandboxes` (`cidrsubnet(bloque, 5, subnet_index)`), con Private Google Access y flow logs. Solo el proyecto del equipo es usuario de red de esa subred |
| Firewall | Allow de su `/22` a su `/22` con prioridad 800, antes del deny entre sandboxes (900) de la spoke |
| CMEK | `cryptoKeyEncrypterDecrypter` en las llaves de 2-security para los agentes de las APIs que el sandbox activa: storage, bigquery, compute (y notebooks con Workbench), aiplatform y run (con agents) |
| VPC-SC | El proyecto entra al perímetro de 2-security (al dry-run si `vpc_sc_modo_prueba`) |
| Presupuesto | `monthly_budget_usd` (o `default_sandbox_budget_usd`) con avisos al 50, 80 y 100 % en el tópico de `cost-guard`, por correo a los administradores de facturación y a `owner_group` (un canal de correo de Cloud Monitoring en el proyecto del sandbox); al 100 % la función apaga GPU, Workbench y endpoints |
| Monitoreo | El proyecto entra al alcance de métricas de `ai-platform`, donde están el tablero de GPU y tokens y la alerta de GPU ociosa |

Servicios, solo si están en `allowed_services`:

- `workbench`: una instancia `<prefijo>-aisbx-<equipo>-workbench` sin IP pública en la subred del equipo, discos con la llave de compute, apagado tras `workbench_idle_minutes` (60) y su propia cuenta `sa-workbench`.
- `vertex-training`: bucket de staging, TensorBoard, metadata store y la cuenta de entrenamiento, con imágenes del repositorio docker compartido.
- `vertex-endpoints`: un endpoint privado por PSC al que solo llega el propio proyecto, más un dataset `<prefijo>_aisbx_<equipo>_registro` en el sandbox con la llave de bigquery y `prompt_log_retention_days` (90) días por partición, donde Vertex AI guarda las peticiones y respuestas. El registro queda en cada sandbox para que ningún equipo vea los prompts de otro; `lectores_registro` da lectura a plataforma. El lado consumidor de PSC se agrega después de desplegar un modelo, con `adjuntos_psc_endpoints` (ver [Conectar PSC](#conectar-psc)).
- `vector-search`: no crea recursos con Terraform. El índice y el index endpoint no aceptan CMEK en el proveedor 6.50 y la política de CMEK de `ai-sandbox` los rechazaría, así que el equipo los crea con la API REST de Vertex AI (`aiplatform` siempre está activa y sus científicos de datos e ingenieros ML tienen `roles/aiplatform.user`). Ver abajo.
- `agents`: servicio de Cloud Run con salida a la subred del equipo, la llave run e invocable solo por los grupos del equipo. La imagen sale de `imagenes_agentes` (si no hay, `<urls_repositorios.docker>/agente-inicial:latest`, una imagen de inicio que plataforma copia al repositorio docker compartido para no salir del perímetro) y las APIs internas que puede llamar, de `servicios_aprobados_agentes`; las dos las decide plataforma.
- `gke-gpu`: no hay clúster por equipo. Los ingenieros ML reciben `roles/container.clusterViewer` en `ai-platform`, suficiente para sacar credenciales del clúster compartido por su endpoint DNS. El acceso a un namespace del equipo se da con RBAC de Kubernetes (un `RoleBinding` al grupo de Google del equipo, con Google Groups for RBAC), fuera de Terraform.
- TPU: solo si `gpu_quota.tpu > 0` y hay `accelerator_approval`. Una VM `v5litepod-<tpu>` Spot en la subred del equipo con su cuenta `sa-tpu`.

## Vector Search con CMEK por la API

Desde dentro del perímetro (Workbench del equipo), con la llave `aiplatform` de `llaves_cmek` de la región:

1. `POST .../indexes` con `encryptionSpec.kmsKeyName` = la llave e `indexUpdateMethod: STREAM_UPDATE`.
2. `POST .../indexEndpoints` con la misma `encryptionSpec` y `privateServiceConnectConfig.enablePrivateServiceConnect: true`, `projectAllowlist` = el proyecto del sandbox.
3. `POST .../indexEndpoints/<id>:deployIndex` con el índice y `dedicatedResources`.

```bash
API=https://us-central1-aiplatform.googleapis.com/v1/projects/<prefijo>-aisbx-<equipo>/locations/us-central1
LLAVE=projects/<proyecto de seguridad>/locations/us-central1/keyRings/<anillo>/cryptoKeys/aiplatform
curl -X POST -H "Authorization: Bearer $(gcloud auth print-access-token)" -H "Content-Type: application/json" \
  "${API}/indexEndpoints" -d '{
  "displayName": "<equipo>-endpoint",
  "privateServiceConnectConfig": {"enablePrivateServiceConnect": true, "projectAllowlist": ["<prefijo>-aisbx-<equipo>"]},
  "encryptionSpec": {"kmsKeyName": "'"${LLAVE}"'"}
}'
```

El ejemplo completo (índice, endpoint y `deployIndex`) está en el README de [`vector-search`](../../modules/vector-search/README.md#cmek). El lado consumidor de PSC hacia el índice desplegado lo crea plataforma con `adjuntos_psc_vector_search`, porque ningún perfil crea recursos de red (ver [Conectar PSC](#conectar-psc)).

## Conectar PSC

El service attachment de un endpoint de Vertex AI o de un index endpoint de Vector Search solo existe después de que el equipo despliega algo, así que el lado consumidor se conecta en un segundo apply sin tocar código:

1. El equipo despliega su modelo en el endpoint (`deployedModels[].privateEndpoints.serviceAttachment` de `gcloud ai endpoints describe`) o su índice en el index endpoint (`deployedIndexes[].privateEndpoints.serviceAttachment` de `gcloud ai index-endpoints describe`) y le pasa el valor a plataforma.
2. Plataforma lo copia en `terraform.tfvars` (la variable `TFVARS_5_SANDBOXES` del pipeline): `adjuntos_psc_endpoints = { <equipo> = "projects/.../serviceAttachments/..." }` o `adjuntos_psc_vector_search = { <equipo> = "..." }`.
3. Se aplica `5-sandboxes` (con `workflow_dispatch` de `terraform-apply` o con el siguiente merge). Se crean una IP interna y una regla de reenvío en la subred del equipo, dentro de su proyecto, y la IP sale en `sandboxes["<equipo>"].ip_psc_endpoint` o `ip_psc_vector_search`.

Si el endpoint se queda sin modelo y Google borra el attachment, al volver a desplegar se repiten los pasos con el valor nuevo. Un equipo que no tiene el servicio en `allowed_services` hace fallar el plan.

## Roles por perfil

Los roles de cada perfil salen de `roles_por_perfil` de 1-org y se dan sobre el proyecto del sandbox:

| Perfil | Quién | Roles |
|---|---|---|
| `lider_equipo` | `owner_group` | Ver el proyecto, Vertex AI, logs y métricas |
| `cientifico_datos` | `groups.cientifico_datos` | Vertex AI, Workbench, BigQuery, objetos de Storage, leer Artifact Registry, logs y métricas |
| `ingeniero_ml` | `groups.ingeniero_ml` | Lo anterior más escribir en Artifact Registry y GKE |
| `revisor` | `groups.revisor` | Solo lectura |

Ningún perfil cambia IAM ni crea redes.

Ningún perfil tiene `iam.serviceAccountUser` sobre el proyecto, porque dejaría actuar como cualquier cuenta del sandbox, incluida la del agente. Los científicos de datos y los ingenieros ML lo reciben solo sobre las cuentas del equipo: `sa-workbench` (con `workbench`) y la de entrenamiento (con `vertex-training`).

Datos: cada ruta `curated/<x>` de `data_access` da `roles/storage.objectViewer` sobre el bucket curated con una condición que solo deja leer y listar bajo `<x>/`, al líder, a los científicos de datos, a los ingenieros ML y a las cuentas de Workbench y de entrenamiento del equipo. El revisor no lee datos. No se da acceso al dataset curated de BigQuery, porque un permiso a nivel de dataset no respeta `data_access`: para consultar con BigQuery, el equipo crea en su sandbox tablas externas sobre los prefijos que puede leer.

El agente de Vertex AI del sandbox recibe `roles/modelarmor.user` en su proyecto, y los agentes de Vertex AI y de Cloud Run leen el repositorio docker compartido.

## Vencimiento y borrado

`expires` queda como etiqueta del proyecto y en la salida `sandboxes`. El flujo programado avisa a los 14 y 3 días y, 7 días después de vencido, abre un PR que borra el archivo ([`teams/README.md`](teams/README.md)). Al hacer merge, el apply destruye todo lo del equipo: servicios, permisos, presupuesto, subred, firewall, la entrada del perímetro y el proyecto (`DELETE`, que lo deja 30 días en papelera antes de borrarlo del todo).

Terraform destruye la subred (que vive en el proyecto host) y el endpoint antes que el proyecto, y Google rechaza borrar un endpoint con modelos desplegados o una subred que todavía usa alguna VM o regla de reenvío. Antes de hacer merge del PR de borrado (el PR trae esta lista), en el proyecto del sandbox:

1. Retirar los modelos desplegados en los endpoints de Vertex AI (`gcloud ai endpoints undeploy-model`), o correr antes el apagado de `cost-guard` (un aviso de presupuesto al 100 % en su tópico), que los retira.
2. Borrar las VM, instancias de Workbench y TPU que el equipo creó a mano en su subred; una VM detenida también la ocupa. Las que creó Terraform se destruyen solas.
3. Borrar las reglas de reenvío y direcciones de PSC creadas a mano en la subred.
4. Quitar al equipo de `adjuntos_psc_endpoints` y `adjuntos_psc_vector_search` (si queda, el plan falla) y de `imagenes_agentes` y `servicios_aprobados_agentes` en `TFVARS_5_SANDBOXES`.

Si el apply falla a medias, se completa la lista y se vuelve a aplicar la etapa con `workflow_dispatch` de `terraform-apply`.

## Entradas

Todas salen de otras etapas por variables; [`terraform.tfvars.example`](terraform.tfvars.example) dice de qué output sale cada una.

| Variable | Origen |
|---|---|
| `carpeta_equipos`, `roles_por_perfil` | 1-org |
| `llaves_cmek`, `perimetro_vpc_sc`, `vpc_sc_modo_prueba` | 2-security |
| `proyecto_host`, `red_spoke`, `bloque_sandboxes` | 3-networks |
| `proyecto_ai_platform`, `lago_datos`, `repositorios`, `urls_repositorios`, `cost_guard` | 4-ai-platform |
| `proyecto_cuota` | `proyecto_semilla` de 0-bootstrap. Solo los presupuestos usan un proveedor con `user_project_override` que cobra las llamadas a Billing Budgets a este proyecto; el resto de las llamadas, incluidas las preferencias de Cloud Quotas, van con el proveedor por defecto y se cobran al proyecto de la cuenta de la etapa (el semilla, donde 0-bootstrap activa `billingbudgets` y `cloudquotas` y le da `serviceusage.serviceUsageConsumer`) |
| `contacto_cuotas` | Correo de plataforma para las solicitudes de cuota de GPU |
| `default_sandbox_budget_usd`, `workbench_idle_minutes`, `prompt_log_retention_days` | Variables del reto (2000, 60, 90) |
| `adjuntos_psc_endpoints`, `adjuntos_psc_vector_search` | Equipo => service attachment, después de que el equipo despliega (ver [Conectar PSC](#conectar-psc)) |
| `directorio_equipos` | `teams` por defecto; las pruebas apuntan a `tests/equipos/` |

## Salidas

`sandboxes`: equipo => `{ proyecto, numero, subred, expira, ip_psc_endpoint, ip_psc_vector_search }`; las IP de PSC son `null` hasta que se pasa el service attachment.

## Límites conocidos

- Todos los sandboxes van en una región (`region`); el archivo de equipo no la elige.
- Vector Search no acepta CMEK en el proveedor 6.50, así que no se crea con Terraform: el equipo crea el índice y el index endpoint por la API (ver arriba) y plataforma conecta el lado consumidor de PSC con `adjuntos_psc_vector_search`.
- La cuota de TPU no se fija aquí: se pide a Google y la VM solo se crea con la aprobación en el archivo. La cuota de GPU de Vertex AI Training tampoco se maneja.
- Workbench no usa Spot (el proveedor no lo permite); el costo lo controlan el apagado por inactividad y el presupuesto.
- El servicio de agentes nace con `agente-inicial:latest` del repositorio docker compartido hasta que plataforma pone la del equipo en `imagenes_agentes`. Plataforma tiene que copiar ahí una imagen de inicio (por ejemplo `us-docker.pkg.dev/cloudrun/container/hello`) antes del primer sandbox con `agents`, porque una imagen de fuera del perímetro no se puede leer.

## Pruebas

`terraform test` con proveedores simulados y archivos de equipo de prueba en `tests/equipos/`.
