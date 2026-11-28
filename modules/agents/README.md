# agents

El servicio donde corre el agente de un equipo. `5-sandboxes` lo instancia en el proyecto del sandbox cuando el equipo tiene `agents` en `allowed_services`.

## Qué crea

- Un servicio de Cloud Run con la imagen del agente (`imagen`, de Artifact Registry). Solo acepta tráfico interno y escala de cero a `max_instancias`.
- Salida directa a la VPC en la subred del sandbox con `ALL_TRAFFIC`: todo lo que el agente llama sale por la VPC, así que le aplican el firewall jerárquico y su lista de dominios permitidos. Las APIs de Google las alcanza por el endpoint de Private Service Connect.
- La imagen cifrada con CMEK (`llave_run`).
- Una cuenta de servicio propia con solo `aiplatform.user` (para llamar a Gemini) y `logging.logWriter` en el proyecto.
- `roles/run.invoker` sobre el agente para los miembros de `invocadores`, y para nadie más; no hay `allUsers`.

## Herramientas limitadas a APIs internas aprobadas

Las herramientas del agente son APIs internas publicadas como servicios de Cloud Run. `servicios_aprobados` es la lista de esos servicios, y la cuenta del agente recibe `roles/run.invoker` en cada uno y en nada más. Una API que no está en la lista rechaza al agente con 403, aunque la red la alcance. Agregar una herramienta es agregar su ID a la lista en un PR.

## Qué no se crea con Terraform

**Vertex AI Agent Builder y Agent Engine** no tienen recurso en el proveedor 6.50 (no existe `reasoning_engine` ni en `google` ni en `google-beta`). Por eso el agente corre en Cloud Run: el equipo arma su agente con el ADK o LangChain, llama a Gemini en Vertex AI con su cuenta de servicio y lo empaqueta como imagen. Las peticiones a Gemini pasan por el piso de Model Armor de la carpeta (`ai-guardrails`). Si el equipo quiere usar Agent Engine, lo despliega con el SDK (`agent_engines.create`) desde su sandbox.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto del sandbox |
| `region` | `us-central1` (por defecto) o `us-east4` |
| `nombre` | Nombre del servicio, por ejemplo `redesaura-aisbx-analitica-agente` |
| `imagen` | Imagen en `<región>-docker.pkg.dev/...` |
| `subred` | Subred compartida del sandbox |
| `llave_run` | ID de la llave CMEK para la imagen |
| `invocadores` | Miembros que pueden llamar al agente |
| `servicios_aprobados` | IDs `projects/<p>/locations/<región>/services/<nombre>` de las APIs internas que puede usar |
| `variables_entorno` | Variables de entorno del contenedor |
| `max_instancias` | 3 por defecto, de 1 a 20 |
| `etiquetas` | Etiquetas obligatorias |

## Salidas

`id`, `uri` y `cuenta_servicio`.

## Requisitos fuera del módulo

APIs `run` y `aiplatform` activas en el sandbox. El agente de Cloud Run del proyecto (`service-<número>@serverless-robot-prod.iam.gserviceaccount.com`) necesita `cryptoKeyEncrypterDecrypter` en `llave_run`, `compute.networkUser` en la subred del sandbox y `artifactregistry.reader` en el repositorio de la imagen. Quien aplica necesita `run.admin` en el sandbox y permiso para cambiar el IAM de cada servicio aprobado.
