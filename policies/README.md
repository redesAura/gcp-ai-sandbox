# policies

Políticas como código para los archivos de equipo (`stages/5-sandboxes/teams/*.yaml`). Están escritas en Rego (sintaxis de OPA v1) y corren con Conftest en cada pull request, antes de cualquier plan. Si un archivo no cumple, el PR no pasa.

- `sandbox.rego`: las reglas.
- `data.yaml`: los límites y las listas. Para cambiar un límite se edita este archivo, no la política.
- `sandbox_test.rego`: pruebas unitarias de cada regla, en el caso que pasa y en el que falla.

## Qué se rechaza

- Falta alguno de los campos obligatorios: `team`, `owner_group`, `expires`, `monthly_budget_usd`, `subnet_index`. También cualquier campo que no esté en `valid_keys` (atrapa errores como `expire:`).
- Archivos con otra extensión que `.yaml` (como `.yml`): `5-sandboxes` solo lee `.yaml`.
- `team` que no tenga de 2 a 13 caracteres `[a-z0-9-]`, empiece con letra y no termine en guion (`^[a-z][a-z0-9-]{0,11}[a-z0-9]$`), o que no coincida con el nombre del archivo.
- `owner_group` que no sea un correo en minúsculas (de ahí sale la etiqueta `owner` del proyecto).
- `expires` que no sea una fecha `AAAA-MM-DD` o que no sea futura. La comparación usa `time.now_ns()`, o sea, el reloj del runner en el momento en que corre el pipeline: un archivo que pasó ayer puede fallar hoy si ya venció. En el CI esta regla solo se aplica a los archivos que cambian en el PR (se pasan en `data.changed_team_files`); así un sandbox vencido que espera su PR de borrado no bloquea los PR de otros equipos. Sin ese dato, como al correrla en local, se revisan todos.
- `monthly_budget_usd` que no sea un entero mayor que 0, o que pase de `max_monthly_budget_usd` (10 000 USD, el tope que puede aprobar un líder de equipo; arriba de eso lo decide plataforma cambiando `data.yaml`).
- `subnet_index` fuera de 0 a 31, o repetido en dos archivos.
- Cuotas de acelerador sin `accelerator_approval`: más de 4 `nvidia-l4`, más de 1 `nvidia-a100`, o cualquier `nvidia-h100` o `tpu`. Con una aprobación (texto no vacío, por ejemplo el número de la solicitud de cuota) se permiten. Cualquier otro acelerador se rechaza, y `tpu` tiene que ser un tamaño de TPU v5e de `tpu_sizes` (1, 4, 8, 16, 32, 64, 128 o 256).
- Servicios fuera de la lista: `workbench`, `vertex-training`, `vertex-endpoints`, `vector-search`, `gke-gpu`, `agents`.
- Rutas de `data_access` que no tengan la forma `curated/<carpeta>` (`curated/` solo no vale) o que mencionen `raw`. Los sandboxes nunca leen la zona raw.
- Rutas de `data_access` bajo un prefijo de `sensitive_prefixes` (vacío por defecto; por ejemplo `curated/clientes`) sin un `data_approval` no vacío, con la referencia de la aprobación del dueño de los datos.
- Perfiles de `groups` distintos de `cientifico_datos`, `ingeniero_ml` y `revisor`, o grupos que no sean correos.

## Modelos permitidos

Qué modelos puede usar un sandbox lo decide la política de organización `vertexai.allowedModels` que aplica `1-org` (módulo `vertex-models`, variable `allowed_models`) sobre la carpeta `ai-sandbox`, y se hace cumplir en tiempo de ejecución. El campo opcional `models` del archivo de equipo es solo informativo: sirve para que el equipo declare los que piensa usar y no da ni quita permisos. Si aparece, cada valor tiene que estar en `allowed_models` de `data.yaml`, que repite el valor por defecto de 1-org (`gemini`, `gemma`, `llama`). Si cambia esa lista en 1-org, hay que cambiarla aquí también.

## Cómo correrlas

Se usa el modo `--combine` para que la política vea todos los archivos juntos (así revisa que `subnet_index` no se repita y que `team` coincida con el nombre del archivo):

```
conftest test --combine --policy policies --data policies/data.yaml stages/5-sandboxes/teams/*.yaml
opa test policies/
```

Para imitar al CI y exigir la fecha futura solo a algunos archivos, se agrega `--data` con un JSON como `{"changed_team_files": ["stages/5-sandboxes/teams/analitica.yaml"]}`.

Probado con Conftest 0.56 y OPA 0.70.
