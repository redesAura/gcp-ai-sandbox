# vertex-models

La lista de modelos de Model Garden que se pueden usar en `ai-sandbox`. `4-ai-platform` la aplica sobre la carpeta con la variable de plataforma `allowed_models`.

## Qué crea

- La política de organización `vertexai.allowedModels` sobre `padre`. Lo que no está en la lista queda bloqueado: un `predict`, `deploy` o `tune` contra un modelo fuera de ella falla con un error de política.
- La política no acepta comodines ni grupos de modelos, así que cada familia de `modelos_permitidos` se traduce a valores explícitos `publishers/<editor>/models/<modelo>:<acción>` con el mapa `familias`:

| Familia | Editor | Acciones |
|---|---|---|
| `gemini` | `google` | `predict`, y `tune` en los modelos que se pueden ajustar |
| `gemma` | `google` | `deploy`, `tune` |
| `llama` | `meta` | `deploy`, `tune`; `predict` en el modelo como servicio |
| `mistral` | `mistralai` | `predict` |

- Los modelos de embeddings de Vertex AI (`text-embedding-005`, `text-multilingual-embedding-002`, `gemini-embedding-001`) entran siempre, salvo que `incluir_embeddings` sea `false`, porque Vector Search los necesita.

Las acciones: `predict` es usar un modelo administrado por API (Gemini, modelos como servicio), `deploy` es desplegar un modelo abierto en un endpoint propio y `tune` es ajustarlo.

## Agregar un modelo

Un modelo nuevo necesita revisión de licencia y de seguridad. Aprobada, se agrega con un PR, de una de estas formas:

- Una familia nueva en `familias_adicionales`, por ejemplo `{ qwen = ["publishers/qwen/models/qwen3:deploy"] }`, y su nombre en `allowed_models`.
- Un valor explícito directo en `allowed_models`, por ejemplo `publishers/google/models/gemma3:deploy`.

El ID del modelo es el que aparece en la ficha de Model Garden. Cuando sale una versión nueva de Gemini hay que agregarla a `familias`: la política no la habilita sola.

## Entradas

| Variable | Descripción |
|---|---|
| `padre` | `folders/<id>` u `organizations/<id>` |
| `modelos_permitidos` | Familias o valores explícitos; no puede estar vacía |
| `familias` | Familia => valores; trae `gemini`, `gemma`, `llama` y `mistral` |
| `familias_adicionales` | Familias que se suman o reemplazan a las de `familias` |
| `incluir_embeddings` | `true` por defecto |
| `modelos_embeddings` | Modelos de embeddings que se agregan |

## Salidas

`valores_permitidos` (la lista efectiva, ordenada) y `politica`.

## Requisitos fuera del módulo

La cuenta que aplica el módulo necesita `roles/orgpolicy.policyAdmin` sobre la carpeta. Las cuotas por proyecto de Vertex AI (GPU de entrenamiento, peticiones por minuto) se fijan por sandbox en `5-sandboxes`, no aquí.
