# data-lake

Crea el lago de datos en el proyecto `<prefijo>-ai-data` con dos zonas: `raw`, cerrada, donde llegan los datos tal como vienen de origen, y `curated`, con la copia ya anonimizada. Curated es la única zona que verán los sandboxes. Lo usa `4-ai-platform`.

Cada zona tiene un bucket (`<nombre>-raw`, `<nombre>-curated`). Curated tiene además un dataset de BigQuery (`<nombre>_curated`, con guiones bajos porque BigQuery no acepta guiones) que se carga solo desde el bucket curated. Raw no tiene dataset: los disparadores de Sensitive Data Protection solo anonimizan archivos de Cloud Storage, así que una tabla raw no tendría camino a curated.

## Qué se aplica a todo

- CMEK en los dos buckets y el dataset, con las llaves `storage` y `bigquery` de `2-security`.
- Acceso uniforme y prevención de acceso público forzada. No hay `allUsers` ni `allAuthenticatedUsers` en ningún permiso; las variables de miembros los rechazan.
- Etiquetas obligatorias (`team`, `owner`, `cost_center`, `expires`, `managed_by`) más `zona`.
- Tag de organización `sensibilidad` por zona, si se pasa `sensibilidad`. Se pega con `google_tags_location_tag_binding` al bucket y, en curated, también al dataset.

## Permisos

| Quién | raw | curated |
|---|---|---|
| `cuentas_dlp` (agente de Sensitive Data Protection) | lee objetos | escribe objetos y tablas |
| `escritores_raw` | solo crea objetos, sin leer | nada |
| `lectores_curated` | nada | solo lee |

`escritores_raw` recibe `roles/storage.objectCreator`, que sube archivos pero no los lee ni los lista. Así nadie fuera del agente de DLP puede leer datos personales sin anonimizar.

Los sandboxes no se configuran aquí. Como el bucket usa acceso uniforme, `5-sandboxes` puede dar lectura por prefijo (`curated/ventas` => objetos `ventas/` del bucket curated) con una condición IAM sobre `resource.name`, o lectura a nivel de dataset o tabla en BigQuery.

## Respaldo (RPO ≤ 24 h)

No hay trabajos de copia. Los buckets tienen versionado y soft delete de 7 días, así que un objeto borrado o sobrescrito se recupera en cualquier momento de esa ventana; las versiones anteriores se borran a los `dias_version_no_actual` días (30 por defecto). El dataset tiene time travel de 7 días, el máximo de BigQuery. Las dos cosas dan un RPO de cero para errores lógicos, que es lo que se protege en un sandbox sin alta disponibilidad multirregión.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto del lago (`<prefijo>-ai-data`) |
| `nombre` | Prefijo de los recursos, por ejemplo `redesaura-aisbx-datos` |
| `region` | `us-central1` (por defecto) o `us-east4` |
| `llave_storage`, `llave_bigquery` | IDs de llave de `llaves_cmek` de 2-security |
| `etiquetas` | Etiquetas obligatorias |
| `lectores_curated` | Miembros que leen curated |
| `escritores_raw` | Miembros que cargan datos a raw |
| `cuentas_dlp` | Agente de DLP, con prefijo `serviceAccount:` (sale de `agente_dlp` de dlp-pipeline) |
| `sensibilidad` | Zona => `tagValues/<id>` de `valores_tags` de 1-org |
| `dias_version_no_actual` | Días que se guardan versiones anteriores |

## Salidas

| Output | Forma |
|---|---|
| `buckets` | `{ raw, curated }` => nombre del bucket |
| `datasets` | `{ curated }` => ID del dataset |
