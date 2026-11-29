# Guía para equipos

Para líderes y miembros de un equipo que trabaja en un sandbox de IA. Explica cómo pedirlo, qué trae y cómo usar GPU sin pasarse del presupuesto. Los detalles técnicos están en los README que se enlazan; aquí va lo que necesitas para trabajar.

## Cómo pido un sandbox

Un sandbox es un archivo YAML en [`stages/5-sandboxes/teams/`](../stages/5-sandboxes/teams/). El paso a paso completo está en [`teams/README.md`](../stages/5-sandboxes/teams/README.md#cómo-pido-un-sandbox). En resumen:

1. La primera vez, plataforma da de alta al equipo: crea los grupos de Google y te deja como dueño de tu archivo en CODEOWNERS.
2. Abres un PR contra `main` que agrega `stages/5-sandboxes/teams/<equipo>.yaml`.
3. El PR revisa el archivo con las políticas de `policies/`. Cuando el pipeline está conectado a GCP, también corre el plan con la estimación de costo de Infracost (un mantenedor de plataforma aprueba antes de que corra).
4. Tú lo apruebas como líder. Al hacer merge, el apply crea el proyecto.

El archivo:

```yaml
team: analitica                       # igual al nombre del archivo, de 2 a 13 caracteres [a-z0-9-]
owner_group: gcp-ai-analitica@empresa.com
expires: 2027-03-31                   # fecha futura
monthly_budget_usd: 3000              # entero mayor que 0, hasta 10 000
subnet_index: 0                       # de 0 a 31, que no use otro archivo
gpu_quota:                            # opcional
  nvidia-l4: 4
  nvidia-a100: 1
accelerator_approval: ""              # obligatorio para H100, TPU o más de 4 L4 / 1 A100
allowed_services: [workbench, vertex-training, vertex-endpoints, vector-search]
data_access: [curated/ventas, curated/clientes_anon]
groups:
  cientifico_datos: [gcp-ai-analitica-ds@empresa.com]
  ingeniero_ml: [gcp-ai-analitica-ml@empresa.com]
  revisor: [gcp-ai-analitica-rev@empresa.com]
```

El formato oficial está en el [contrato](contratos-entre-etapas.md#archivo-de-equipo). El PR no pasa si:

- falta `team`, `owner_group`, `expires`, `monthly_budget_usd` o `subnet_index`, o hay un campo que no existe (por ejemplo `expire:`);
- `team` no coincide con el nombre del archivo;
- `expires` no es una fecha `AAAA-MM-DD` futura;
- el presupuesto no es mayor que 0 o pasa de 10 000 USD al mes (arriba de eso decide plataforma);
- `subnet_index` está fuera de 0 a 31 o ya lo usa otro equipo;
- pides más de 4 `nvidia-l4`, más de 1 `nvidia-a100`, o cualquier `nvidia-h100` o `tpu` sin `accelerator_approval`;
- un servicio no está en la lista: `workbench`, `vertex-training`, `vertex-endpoints`, `vector-search`, `gke-gpu`, `agents`;
- `data_access` tiene algo que no empieza con `curated/` o que menciona `raw`;
- `groups` tiene un perfil distinto de `cientifico_datos`, `ingeniero_ml` o `revisor`;
- el costo fijo estimado por Infracost supera `monthly_budget_usd`.

La lista completa de reglas está en [`policies/README.md`](../policies/README.md).

## Qué recibes

Un proyecto `<prefijo>-aisbx-<equipo>` dentro de la carpeta `ai-sandbox/equipos`, con:

- su propia subred `/22` en la VPC compartida, sin IP públicas y sin ruta hacia otros sandboxes ni hacia producción;
- el proyecto dentro del perímetro de VPC Service Controls: los datos no se pueden copiar fuera;
- todo lo que guarda datos cifrado con las llaves de la empresa (CMEK);
- salida a Internet solo por HTTPS a PyPI, Hugging Face, GitHub y Anaconda;
- un presupuesto mensual con avisos y apagado automático;
- los servicios que pediste en `allowed_services`.

Qué crea cada servicio está en [5-sandboxes](../stages/5-sandboxes/README.md#qué-se-crea-por-equipo).

## Roles por perfil

| Perfil | Quién | Qué puede hacer |
|---|---|---|
| `lider_equipo` | `owner_group` | Ver el proyecto, Vertex AI, logs y métricas; leer los datos de `data_access` |
| `cientifico_datos` | `groups.cientifico_datos` | Vertex AI, Workbench, BigQuery, objetos de Storage, leer imágenes, logs y métricas |
| `ingeniero_ml` | `groups.ingeniero_ml` | Lo mismo, más subir imágenes a Artifact Registry y entrar al clúster de GKE compartido |
| `revisor` | `groups.revisor` | Solo lectura; no lee datos |

Ningún perfil puede cambiar permisos ni crear redes. Si necesitas algo de red (por ejemplo la IP privada para consultar un índice de Vector Search), lo pide el líder a plataforma. Los roles exactos están en [5-sandboxes](../stages/5-sandboxes/README.md#roles-por-perfil).

## Cómo leo los datos curados

Los sandboxes solo ven la zona `curated` del lago de datos, que ya pasó por la anonimización de Sensitive Data Protection. La zona `raw` no la ve nadie.

Cada ruta `curated/<x>` de `data_access` te da lectura sobre los objetos `<x>/` del bucket curated (output `lago_datos.buckets.curated` de 4-ai-platform), y nada más. Desde Workbench:

```bash
gcloud storage ls gs://<bucket curated>/ventas/
```

No hay acceso al dataset curated de BigQuery, porque un permiso sobre el dataset completo no respeta las rutas de `data_access`. Para consultar con SQL, crea en tu sandbox una tabla externa sobre tu prefijo:

```sql
CREATE SCHEMA IF NOT EXISTS `<prefijo>-aisbx-<equipo>.datos`
  OPTIONS (location = 'us-central1', default_kms_key_name = '<llave bigquery>');

CREATE EXTERNAL TABLE `<prefijo>-aisbx-<equipo>.datos.ventas`
  OPTIONS (format = 'CSV', uris = ['gs://<bucket curated>/ventas/*.csv'], skip_leading_rows = 1);
```

El dataset tiene que llevar la llave `bigquery` de la región, porque `ai-sandbox` rechaza datasets sin CMEK. Si necesitas otra ruta, se agrega a `data_access` con un PR.

## Cómo uso GPU sin gastar de más

La GPU es lo que más cuesta. Estas son las piezas que te protegen y lo que te toca a ti.

**Spot por defecto.** Los nodos de GPU del clúster compartido, las TPU y los ejemplos de Vertex AI Training usan Spot, que cuesta mucho menos pero Google puede interrumpir. Guarda checkpoints en el bucket de staging y retoma desde el último ([vertex-training](../modules/vertex-training/README.md)).

**El clúster compartido escala a cero.** Los node pools de GPU del clúster de GKE arrancan en cero nodos y crecen cuando un pod pide GPU. Cuando terminan los pods, vuelven a cero solos. No dejes pods corriendo que pidan GPU. Para entrar, tu equipo necesita `gke-gpu` en `allowed_services` y ser `ingeniero_ml`. La prueba más simple es el [job de `nvidia-smi`](../stages/4-ai-platform/README.md#primer-trabajo-con-gpu): pide una L4 Spot, imprime la GPU y termina. El namespace de tu equipo lo crea plataforma con RBAC de Kubernetes.

**Workbench se apaga solo.** La instancia de Workbench se detiene después de 60 minutos sin uso. Tu trabajo en disco se conserva; vuelve a encenderla desde la consola o con `gcloud workbench instances start`. Workbench no puede ser Spot, así que el apagado por inactividad es lo que controla su costo. Si una VM con GPU pasa 60 minutos con la GPU por debajo del 5 %, la alerta de GPU ociosa también la detiene.

**El presupuesto apaga todo al 100 %.** `monthly_budget_usd` crea un presupuesto mensual del proyecto con avisos al 50, 80 y 100 %. Los avisos del 50 y el 80 % llegan por correo a los administradores de facturación; pide a plataforma que te reenvíe o que agregue un canal para tu equipo. Al llegar al 100 %, la función de `cost-guard`:

- detiene las VM con GPU y todas las instancias de Workbench del sandbox;
- escala a cero los node pools con GPU del proyecto;
- retira los modelos desplegados en los endpoints de Vertex AI.

No borra nada. Para volver a trabajar, el líder sube `monthly_budget_usd` con un PR, o se espera al mes siguiente. Después enciendes tú lo que necesites (ver [el runbook](runbooks.md#un-presupuesto-llegó-al-100-)).

**Cuotas.** `gpu_quota` fija el máximo de GPU de Compute Engine (VM y Workbench) del proyecto, tanto normales como Spot. Sin aprobación puedes pedir hasta 4 `nvidia-l4` y 1 `nvidia-a100`. Para más, o para cualquier `nvidia-h100` o `tpu`, el líder abre un issue con la solicitud. Si plataforma la aprueba, te da una referencia (por ejemplo el número del issue) que pones en `accelerator_approval` en el mismo PR que sube `gpu_quota`. Google todavía tiene que conceder la cuota, y para H100 y TPU puede tardar días o semanas: pídelas con tiempo. La cuota de GPU de Vertex AI Training es aparte y no se maneja desde el archivo.

**Quita los modelos de los endpoints.** Un modelo desplegado en un endpoint cobra mientras está desplegado, aunque nadie lo llame, porque mantiene al menos una réplica. Al terminar el día:

```bash
gcloud ai endpoints undeploy-model <id endpoint> --region=us-central1 --deployed-model-id=<id>
```

Al volver a desplegarlo cambia la conexión de PSC; el [README de vertex-endpoints](../modules/vertex-endpoints/README.md#fuera-de-horario) explica cómo y la opción de escalar a cero en vista previa. Lo mismo con Vector Search: un índice desplegado cobra por hora; usa `undeployIndex` cuando no lo uses.

## Vector Search con CMEK

Terraform no puede ponerle la llave de la empresa a un índice de Vector Search, y `ai-sandbox` rechaza crearlo sin llave. Por eso, con `vector-search` en `allowed_services`, tu equipo crea el índice y su endpoint con la API REST de Vertex AI, desde Workbench, pasando `encryptionSpec.kmsKeyName` con la llave `aiplatform` de la región. Los comandos completos están en el [README de vector-search](../modules/vector-search/README.md#cmek). Cuando el índice esté desplegado, pide a plataforma la IP privada para consultarlo.

## Modelos permitidos

Solo se pueden usar los modelos de Model Garden de la lista de la organización: hoy las versiones vigentes de Gemini, Gemma y Llama, más los modelos de embeddings que usa Vector Search. Un modelo fuera de la lista falla con un error de política. La lista exacta está en [vertex-models](../modules/vertex-models/README.md#qué-crea).

Los modelos Gemini 3.x se llaman en la ubicación `global` (`https://aiplatform.googleapis.com/v1/projects/<tu proyecto>/locations/global/publishers/google/models/gemini-3.5-flash-lite:generateContent`); en `us-central1` responden que el modelo no existe. Así se probó en el primer despliegue:

```bash
curl -X POST "https://aiplatform.googleapis.com/v1/projects/<tu proyecto>/locations/global/publishers/google/models/gemini-3.5-flash-lite:generateContent" \
  -H "Authorization: Bearer $(gcloud auth print-access-token)" -H "Content-Type: application/json" \
  -d '{"contents":[{"role":"user","parts":[{"text":"Hola"}]}]}'
```

Para pedir un modelo nuevo, abre un issue con el nombre del modelo en Model Garden y para qué lo necesitas. Plataforma y seguridad revisan la licencia y la seguridad; si se aprueba, plataforma lo agrega en `1-org` con un PR. Toda llamada a Gemini pasa además por los filtros de Model Armor ([ai-guardrails](../modules/ai-guardrails/README.md)), y las peticiones y respuestas de tus endpoints quedan 90 días en un dataset de tu sandbox.

## Vencimiento y borrado

Todo sandbox tiene fecha de fin en `expires`. Un flujo diario la revisa:

- 14 y 3 días antes, abre o actualiza un issue con la etiqueta `vencimiento` que menciona al líder;
- el día que vence, avisa que el sandbox se borrará 7 días después;
- 7 días después de vencido, abre un PR que borra tu archivo. Al hacer merge, se destruye el proyecto con todo lo que tiene, incluido el registro de peticiones.

Para extenderlo, abre un PR que cambie `expires`; lo apruebas tú. Si ya llegó el PR de borrado, pide a plataforma que lo cierre y extiende la fecha. Lo que queda en el proyecto se borra con él. Si quieres conservar algo (un modelo, resultados), habla con plataforma antes de que venza: el perímetro no deja copiar datos fuera, así que hay que moverlo a un proyecto de la plataforma.
