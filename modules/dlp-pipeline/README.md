# dlp-pipeline

Es el canal de anonimización del lago de datos. Usa Sensitive Data Protection para pasar los archivos de la zona raw a curated con los datos personales enmascarados, y después revisa curated para comprobar que no quedó nada sin enmascarar. Lo usa `4-ai-platform` en el proyecto `<prefijo>-ai-data`, junto con `data-lake`.

## Cómo funciona

1. La plantilla de inspección `datos-personales` busca los infoTypes de `tipos_info`. Por defecto: correo, teléfono, nombre de persona, tarjeta de crédito, CURP, pasaporte mexicano, dirección IP y domicilio.
2. La plantilla de anonimización `reemplazo-por-infotype` cambia cada hallazgo por el nombre de su infoType (`juan@empresa.com` => `[EMAIL_ADDRESS]`). Sirve igual para texto libre que para CSV y TSV, así que no hace falta una plantilla aparte para datos estructurados.
3. El disparador `anonimizar-raw` corre según `horario` (cada 24 h por defecto), inspecciona los archivos de texto, CSV y TSV de raw que cambiaron desde la corrida anterior y con la acción `deidentify` escribe la copia enmascarada en curated, con la misma ruta. Los hallazgos van a la tabla `hallazgos_raw` y el detalle de cada transformación a `transformaciones_raw`.
4. El disparador `verificar-curated` inspecciona curated con la misma plantilla y guarda lo que encuentre en `hallazgos_curated`, además de mandar un resumen a Security Command Center. Si esa tabla está vacía, curated no tiene datos personales: así se demuestra el objetivo de cero datos sin anonimizar, verificado con Sensitive Data Protection.

No se usa Dataflow. La acción `deidentify` del disparador ya lee raw y escribe curated, y un pipeline de Dataflow solo agregaría workers, una red y una llave más que mantener.

## Permisos

El agente de servicio de DLP (`service-<número>@dlp-api.iam.gserviceaccount.com`) escribe en el dataset de hallazgos, que crea este módulo con CMEK. Su acceso a los buckets lo da `data-lake`: la etapa pasa el output `agente_dlp`, con el prefijo `serviceAccount:`, a `cuentas_dlp`. El correo se calcula con el número de proyecto, así que no hay un ciclo entre los dos módulos.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto del lago (`<prefijo>-ai-data`) |
| `region` | `us-central1` (por defecto) o `us-east4` |
| `bucket_raw`, `bucket_curated` | Salida `buckets` de data-lake, sin `gs://` |
| `dataset_hallazgos` | ID del dataset de hallazgos (por defecto `dlp_hallazgos`) |
| `llave_bigquery` | Llave KMS del dataset de hallazgos |
| `tipos_info` | infoTypes a buscar y enmascarar |
| `horario` | Cada cuánto corren los disparadores, de `86400s` a `5184000s` |
| `etiquetas` | Etiquetas obligatorias |

## Salidas

| Output | Forma |
|---|---|
| `plantillas` | `{ inspeccion, anonimizacion }` => ID de plantilla |
| `disparadores` | `{ anonimizar, verificar }` => ID del job trigger |
| `dataset_hallazgos` | ID del dataset de hallazgos |
| `agente_dlp` | Correo del agente de servicio de DLP |
