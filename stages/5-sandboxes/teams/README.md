# Archivos de equipo

Cada archivo `<equipo>.yaml` de esta carpeta es un sandbox. `5-sandboxes` crea un proyecto `aisbx-<equipo>` por archivo, y lo destruye cuando el archivo se borra. El formato está en [`docs/contratos-entre-etapas.md`](../../../docs/contratos-entre-etapas.md#archivo-de-equipo); `analitica.yaml` y `riesgos.yaml` son ejemplos.

## Cómo pido un sandbox

1. Antes de la primera vez, plataforma da de alta al equipo: crea los grupos (`owner_group` y los de cada perfil) y agrega en `.github/CODEOWNERS` la línea que deja al líder como dueño del archivo:

   ```
   /stages/5-sandboxes/teams/<equipo>.yaml   @redesAura/lider-<equipo>
   ```

2. El líder crea una rama, agrega `stages/5-sandboxes/teams/<equipo>.yaml` y abre un PR contra `main`. El nombre del archivo tiene que ser igual a `team`. Para elegir `subnet_index`, toma un número de 0 a 31 que no use otro archivo.
3. El PR corre:
   - las políticas (`policies/`): fecha de expiración futura, presupuesto, cuotas de GPU, servicios, modelos (informativo) y que `data_access` solo tenga rutas `curated/<carpeta>`, con `data_approval` si alguna está bajo un prefijo sensible de `policies/data.yaml`;
   - el plan de `5-sandboxes` con la estimación de Infracost publicada como comentario. El plan espera la aprobación de un mantenedor de plataforma en el environment `plan` antes de recibir credenciales (ver [Aprobaciones en GitHub](#aprobaciones-en-github)). Si el costo fijo estimado del sandbox supera `monthly_budget_usd`, el PR queda bloqueado.
4. Lo aprueba el líder del equipo (dueño del archivo en CODEOWNERS). No hace falta plataforma, salvo que el PR toque otros archivos.
5. Al hacer merge, el apply crea el proyecto.

Pedir más de 4 `nvidia-l4`, más de 1 `nvidia-a100`, o cualquier `nvidia-h100` o `tpu` necesita `accelerator_approval` con la referencia de la solicitud de cuota aprobada por plataforma. Un presupuesto mayor a 10 000 USD al mes no lo puede aprobar el líder: plataforma tiene que subir el tope en `policies/data.yaml`.

## Vencimiento y borrado

Todos los días un flujo programado revisa `expires`:

- 14 días y 3 días antes, abre (o actualiza) un issue con la etiqueta `vencimiento` que menciona a los dueños del archivo en CODEOWNERS.
- El día que vence, avisa que el sandbox se borrará 7 días después.
- A los 7 días de vencido, abre un PR que borra el archivo, con la lista de lo que hay que limpiar a mano antes del merge (modelos desplegados, VM y reglas de PSC creadas a mano; ver [Vencimiento y borrado](../README.md#vencimiento-y-borrado)). Al hacer merge, el apply destruye el proyecto.

Para extender un sandbox basta un PR que cambie `expires`, aprobado por el líder. Para conservarlo después de que llegó el PR de borrado, se cierra ese PR y se extiende la fecha.

## Aprobaciones en GitHub

CODEOWNERS solo dice quién tiene que aprobar cada archivo; el número de aprobaciones se configura en la protección de `main` (o en un ruleset):

- Requerir PR, revisión de los code owners y que pasen los checks de `terraform-ci` (incluye `policies`) y `terraform-plan`.
- Dos aprobaciones de plataforma para la base (`modules/`, `stages/0-bootstrap` a `stages/4-ai-platform`, el código de `5-sandboxes`, `policies/` y `.github/`). Si los rulesets de la organización permiten exigir revisores por ruta, esa regla se pone solo sobre esas rutas; si no, la protección de rama pide dos aprobaciones en todos los PR, y en los de equipo una de ellas es la del líder.
- Environments `1-org` a `5-sandboxes` con los aprobadores del apply de cada etapa (plataforma para 1 a 4; `5-sandboxes` puede ir sin aprobación extra porque el líder ya aprobó el PR), limitados a la rama `main`.
- Environment `plan` con aprobadores de plataforma: un mantenedor revisa el PR antes de que su código reciba credenciales de solo lectura para el plan.
- Environment `drift` limitado a la rama `main`, sin aprobadores, para la detección de drift diaria.
- Cada cuenta de GCP solo se entrega a jobs de su environment (lo exige Workload Identity Federation en 0-bootstrap), así que estas reglas no se pueden saltar editando los workflows en un PR.

## Qué necesita el pipeline para conectarse a GCP

Mientras no exista la cuenta de GCP, solo corren los checks estáticos, las políticas y los avisos de vencimiento. Para activar plan, apply, drift y borrado:

- Variable `GCP_HABILITADO` = `true`.
- Variables `WIF_PROVIDER` (output `proveedor_wif` de 0-bootstrap), `CUENTAS_POR_ETAPA` (`terraform output -json cuentas_por_etapa`, cuentas que aplican cambios y solo se pueden usar desde `main`), `CUENTAS_PLAN_POR_ETAPA` (`terraform output -json cuentas_plan_por_etapa`, cuentas de solo lectura para el plan de los PR), `TF_STATE_BUCKET` y una `TFVARS_<ETAPA>` por etapa con el contenido de su `terraform.tfvars` (por ejemplo `TFVARS_1_ORG`, `TFVARS_5_SANDBOXES`).
- Secreto `INFRACOST_API_KEY` para la estimación de costo.
- Secreto opcional `PR_TOKEN` (token de una GitHub App con permiso de contenido y PR) para que los PR de borrado disparen los checks; con el token por defecto de Actions el PR se abre pero los checks no corren. También hay que permitir en el repositorio que Actions cree PR.
