# Piso de Model Armor

Filtros mínimos de Model Armor (inyección de prompts y jailbreak, datos personales, contenido dañino y URL maliciosas) para una carpeta, la organización o un proyecto.

Google solo deja conectar el piso a Vertex AI (`integrated_services = ["AI_PLATFORM"]`) a nivel proyecto; en una carpeta o en la organización esa opción falla con `Integrated services can't be updated at folder/org level floor settings`. Por eso el submódulo la activa solo cuando `padre` es un proyecto: 4-ai-platform lo usa en la carpeta `ai-sandbox` (mínimo para las plantillas) y en ai-platform, y 5-sandboxes en cada sandbox.

| Variable | Descripción |
|---|---|
| `padre` | `folders/<id>`, `organizations/<id>` o `projects/<id>` |
| `nivel_confianza` | `LOW_AND_ABOVE`, `MEDIUM_AND_ABOVE` (por defecto) o `HIGH` |

Salida: `id`.
