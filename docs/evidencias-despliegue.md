# Evidencias del primer despliegue

Resultados de los criterios de aceptación del reto en el primer despliegue real (organización `emiliano-george-org`, cuenta de facturación de free trial, noviembre de 2026). El perfil de free trial y sus límites están en [`despliegue.md`](despliegue.md#despliegue-en-una-cuenta-de-free-trial).

| Criterio | Estado | Evidencia |
|---|---|---|
| La plataforma se despliega desde cero (etapas 0 a 4) sin errores; un segundo plan reporta cero cambios | Cumplido | `terraform plan -detailed-exitcode` de 0-bootstrap a 5-sandboxes sale con 0 y "No changes" (28 nov 2026). Los errores del primer intento están corregidos en el código y registrados en `decisions.md` |
| Un sandbox nuevo se crea desde un YAML en menos de 30 minutos | Cumplido | `teams/analitica.yaml` creó `redesaura-aisbx-analitica` con un `terraform apply` de 5-sandboxes (unos 20 minutos, la mayor parte el endpoint privado por PSC) |
| Un modelo fuera de la lista permitida es rechazado por la política | Cumplido | `gemini-3.7-flash` en el sandbox: `400 FAILED_PRECONDITION: Organization Policy constraint constraints/vertexai.allowedModels violated` |
| Model Armor bloquea un intento de inyección de prompts | Cumplido | `promptFeedback.blockReason = MODEL_ARMOR`: "Blocked by Model Armor Floor Setting: ... Prompt Injection and Jailbreak filters" |
| Model Armor bloquea una fuga de datos personales de prueba | No verificable en free trial | Con datos de tarjeta y SSN de prueba, Vertex AI responde `403 Access requires an eligible paid billing account`: el filtro de datos sensibles de Model Armor pide una cuenta de pago |
| Una instancia de Workbench inactiva se apaga a los 60 minutos | Cumplido | Encendida a las 00:36 UTC y sin uso, la detuvo el agente de Notebooks (`service-<número>@gcp-sa-notebooks`) a las 01:38 UTC, 62 minutos después |
| Al agotar el presupuesto de prueba, las GPU y endpoints del sandbox se detienen solos | Cumplido | Un aviso de presupuesto al 100 % (3001 de 3000 MXN) publicado en `redesaura-cost-guard-avisos` hizo que la función registrara "presupuesto agotado: apagado ejecutado" y el Workbench del sandbox pasó de `ACTIVE` a `STOPPED` en 20 segundos. Los pasos de GKE y TPU, cuyas APIs el sandbox no usa, ahora se registran como informativos. Repetido con el perímetro de VPC-SC aplicado: el Workbench se detuvo en 47 segundos |
| Copiar datos fuera del perímetro VPC-SC falla y queda registrado | Cumplido | Con el perímetro aplicado, leer `gs://redesaura-ai-data-lago-curated/demo/prueba-vpcsc.txt` desde la red del Tec funciona, pero copiarlo a un bucket de la semilla (fuera del perímetro) falla con `403 Request is prohibited by organization's policy`. El bucket `auditoria-org` registra la violación `RESOURCES_NOT_IN_SAME_SERVICE_PERIMETER` (egreso hacia `projects/667305616501`, sin dry-run) |
| RAG con Gemini y Vector Search, ajuste fino en GPU Spot, modelo de Model Garden en endpoint privado | Fuera del free trial | Sin GPU en free trial; Vector Search se crea por API con CMEK (ver `modules/vector-search/README.md`) |

## Notas del free trial

- Las llamadas a Gemini en `locations/global` a veces responden `403 Access requires an eligible paid billing account in a supported region`, según el modelo y la región a la que las enrute Google: `gemini-3.5-flash-lite` respondió con el perímetro aplicado y `gemini-3.1-flash-lite` no. No es un bloqueo de la plataforma.
- Antes de aplicar el perímetro se revisaron las violaciones del dry-run y se agregaron reglas para Cloud Build y la función de cost-guard (corren fuera de la red del perímetro), y las APIs del autoscaler de GKE y del agente de Workbench a los servicios accesibles desde la VPC.
- La exportación de facturación escribe en `redesaura-security:facturacion` con el perímetro aplicado, sin violaciones, y la vista `costo_por_equipo` de `redesaura-ai-platform` responde. Las consultas en proyectos de `ai-sandbox` deben indicar la llave CMEK de BigQuery; la llave predeterminada del proyecto no basta para la política `restrictNonCmekServices`.
