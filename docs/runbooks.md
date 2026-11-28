# Runbooks

Procedimientos cortos para el equipo de plataforma. Cada uno dice cómo se ve el problema, qué revisar, qué hacer y dónde está el detalle. Como nada se ha desplegado, ninguno se ha probado en una organización real.

Varios pasos dicen "aplicar la etapa". El flujo `terraform-apply` solo corre cuando un merge cambia archivos de esa etapa o de un módulo que usa; no tiene disparador manual. Si no hay cambio de código que hacer (por ejemplo después de cambiar una variable `TFVARS_*` o un secreto), la etapa se aplica a mano con su cuenta, como en [el despliegue](despliegue.md#aplicar-una-etapa-a-mano).

## Un presupuesto llegó al 100 %

**Síntomas.** Un equipo dice que su Workbench se apagó, que su endpoint ya no tiene modelo o que sus VM con GPU están detenidas. Los administradores de facturación recibieron el correo del 100 %.

**Revisar.**

- Logs de la función `<prefijo>-cost-guard-apagado` en `<prefijo>-ai-platform` (Cloud Run, JSON). Cada mensaje dice el proyecto, qué detuvo y si algún paso falló.
- En Billing > Presupuestos, el presupuesto `presupuesto <prefijo>-aisbx-<equipo>`: gasto contra monto.
- Si el aviso no era de un sandbox real: la función ignora todo proyecto que no empiece con `<prefijo>-aisbx-`, así que nada fuera de los sandboxes se detuvo.

**Qué se detuvo.** VM con GPU (no los nodos de GKE), todas las instancias de Workbench, autoescalado y nodos de los node pools con GPU del proyecto, y todos los modelos desplegados en endpoints de Vertex AI de `us-central1` y `us-east4`. No se borra nada.

**Pasos.**

1. Hablar con el líder: ¿el gasto era esperado? Si no, buscar qué lo causó en la vista `costo_por_equipo` (por SKU y acelerador) antes de encender nada.
2. Si hace falta más presupuesto, el líder abre un PR que sube `monthly_budget_usd`. Hasta 10 000 USD lo aprueba el líder; arriba de eso plataforma cambia `max_monthly_budget_usd` en [`policies/data.yaml`](../policies/data.yaml) en el mismo PR. El apply de 5-sandboxes actualiza el presupuesto.
3. No encender nada antes de subir el presupuesto: Billing manda el aviso varias veces al día y la función volvería a apagarlo.
4. Con el presupuesto nuevo, el equipo enciende lo suyo: `gcloud workbench instances start`, `gcloud compute instances start` y volver a desplegar los modelos. Después de volver a desplegar un modelo, el service attachment de PSC cambia y hay que actualizar `adjunto_servicio` ([vertex-endpoints](../modules/vertex-endpoints/README.md#riesgos-conocidos)). Un node pool con GPU dentro del sandbox necesita que se le vuelva a activar el autoescalado.
5. Si no se sube, el equipo espera al primer día del mes siguiente, cuando el gasto del presupuesto vuelve a empezar de cero.

Sin confirmar: `google_workbench_instance` tiene `desired_state`, que el proveedor da por defecto como `ACTIVE`. Si es así, el siguiente apply de 5-sandboxes enciende las instancias que la función o el apagado por inactividad detuvieron. Revisar en el plan antes de aprobarlo.

Detalle: [cost-guard](../modules/cost-guard/README.md).

## Drift detectado

**Síntomas.** Un issue abierto `Drift en <etapa>` con la etiqueta `drift`, creado por el flujo `tareas-programadas`. Trae el resumen del plan y el enlace a la ejecución.

**Revisar.**

- El plan completo en la ejecución enlazada: qué recurso y qué atributo cambió.
- Quién lo cambió: los logs de auditoría (Admin Activity) del bucket `auditoria-org` de `<prefijo>-logging`, con Log Analytics, filtrando por el nombre del recurso.
- Causas conocidas que no son un error: el apagado por presupuesto o por inactividad en 5-sandboxes, una versión nueva del secreto `vpn-psk` en 3-networks, o una variable `TFVARS_*` que cambió sin aplicar.

**Pasos.**

1. Si el cambio no debía hacerse: aplicar la etapa para volver al código. Avisar a quien lo hizo; los cambios a la base se hacen solo desde el pipeline.
2. Si el cambio estaba bien: llevarlo al código con un PR y aplicar.
3. Si es un cambio que Terraform nunca debe pelear (lo hace un proceso fuera de Terraform), agregar `ignore_changes` en el recurso con un PR.
4. El issue se cierra solo cuando el plan del día siguiente sale limpio.

Detalle: [`.github/workflows/terraform-etapa.yml`](../.github/workflows/terraform-etapa.yml).

## Sandbox por vencer, extenderlo o recuperarlo

**Síntomas.** Un issue `Sandbox <equipo> vence el <fecha>` con la etiqueta `vencimiento` (14 y 3 días antes, y el día que vence), o un PR `Borrar sandbox vencido <equipo>` 7 días después.

**Revisar.** Que el líder haya visto el issue (lo menciona por CODEOWNERS; si dice "sin CODEOWNERS", falta su línea).

**Extenderlo.**

1. El líder abre un PR que cambia `expires` en su archivo y lo aprueba.
2. Si ya existe el PR de borrado, plataforma lo cierra sin merge. Mientras exista un PR abierto en la rama `borrado/<equipo>`, el flujo no abre otro.

**Recuperarlo después del borrado.** El merge del PR de borrado destruye el proyecto con `deletion_policy = DELETE`, que lo deja 30 días en la papelera. La subred, el firewall, el presupuesto y los permisos se destruyen de verdad. Dentro de esos 30 días:

1. `gcloud projects undelete <prefijo>-aisbx-<equipo>`.
2. PR que vuelve a agregar el archivo del equipo con un `expires` futuro y el mismo `subnet_index`.
3. Antes del apply, importar el proyecto en el estado de 5-sandboxes con la cuenta de la etapa:
   ```bash
   terraform import 'module.proyecto["<equipo>"].google_project.proyecto' <prefijo>-aisbx-<equipo>
   ```
4. Hacer merge. El apply recrea la subred, los permisos, el presupuesto y los servicios que falten. Los datos que tenía el proyecto (buckets, datasets) vuelven con el `undelete`, pero hay que revisar recurso por recurso: lo que ya existe y no está en el estado hace fallar el apply y también hay que importarlo.

Pasados los 30 días no se puede recuperar.

Detalle: [`teams/README.md`](../stages/5-sandboxes/teams/README.md#vencimiento-y-borrado) y [`.github/workflows/tareas-programadas.yml`](../.github/workflows/tareas-programadas.yml).

## Agregar un modelo a la lista permitida (y revisión trimestral)

**Síntomas.** Un equipo pide un modelo nuevo, o llamadas a Gemini empiezan a fallar porque Google retiró una versión. Una vez por trimestre toca la revisión aunque nadie lo pida.

**Revisar.**

- Para un modelo nuevo: licencia (uso comercial, restricciones) y revisión de seguridad con el grupo de seguridad.
- Para la revisión trimestral: la [página de versiones de modelos](https://docs.cloud.google.com/vertex-ai/generative-ai/docs/learn/model-versions) de Google, con las fechas de retiro.

**Pasos.**

1. PR en [`modules/vertex-models`](../modules/vertex-models/README.md#agregar-un-modelo) que agrega la versión a `familias` (o una familia nueva en `familias_adicionales` y su nombre en `allowed_models` de 1-org), y quita las versiones retiradas.
2. Si cambia una familia en `allowed_models`, cambiarla también en `allowed_models` de [`policies/data.yaml`](../policies/data.yaml), que repite la lista para el campo opcional `models` de los archivos de equipo.
3. Merge y apply de 1-org, que es la etapa que aplica la política `vertexai.allowedModels`.
4. Avisar a los equipos qué entró y qué salió. Anotar la fecha de la revisión en el README de `vertex-models`.

## Rotar la PSK de la VPN

**Síntomas.** Rotación programada, cambio de personal con acceso a la llave, o sospecha de que se filtró.

**Revisar.** Que la VPN esté encendida (`habilitar_vpn = true` en 3-networks) y que el equipo de red on-premises esté disponible: los túneles se caen hasta que los dos lados tengan la llave nueva.

**Pasos.**

1. Acordar una ventana con el equipo de red on-premises.
2. Generar la llave y guardarla como versión nueva del secreto:
   ```bash
   openssl rand -base64 32 | tr -d '\n' | gcloud secrets versions add <prefijo>-vpn-psk --project <prefijo>-security --data-file=-
   ```
3. Aplicar 3-networks. El módulo lee la última versión del secreto; el plan debe mostrar que cambian los dos túneles.
4. El equipo de red pone la llave nueva en el gateway on-premises. Revisar que los dos túneles y las sesiones BGP vuelvan a `ESTABLISHED`.
5. Desactivar la versión anterior: `gcloud secrets versions disable <versión> --secret <prefijo>-vpn-psk --project <prefijo>-security`.

La llave queda en el estado de Terraform (cifrado en el bucket de 0-bootstrap), así que un plan aprobado también la puede leer. Detalle: [hybrid-connectivity](../modules/hybrid-connectivity/README.md) y [3-networks](../stages/3-networks/README.md#vpn).

## Violación de VPC-SC en los logs

**Síntomas.** Una llamada falla con `Request is prohibited by organization's policy` y un `vpcServiceControlsUniqueIdentifier`. Con el perímetro en dry-run no falla nada, pero la violación queda en los logs.

**Revisar.** En el bucket `auditoria-org` de `<prefijo>-logging`:

```
protoPayload.metadata.@type="type.googleapis.com/google.cloud.audit.VpcServiceControlAuditMetadata"
protoPayload.metadata.vpcServiceControlsUniqueId="<identificador>"
```

Anotar `violationReason`, el servicio y el método, la identidad que llamó, la IP de origen y si es `dryRun`.

**Pasos.**

1. Si es legítimo (un servicio que la plataforma necesita y no estaba en la lista, una IP corporativa nueva, la descarga de pesos de un modelo de Model Garden desde buckets de Google), PR en 2-security: `servicios_accesibles_vpc`, `rangos_ip_corporativos` o una regla de egreso, según el caso. Revisar con seguridad antes del merge.
2. Si no es legítimo (alguien intenta copiar datos a un proyecto o bucket fuera del perímetro), no cambiar nada: avisar al grupo de seguridad, que decide si es un incidente.
3. En el primer despliegue, con `vpc_sc_modo_prueba = true`: revisar las violaciones de una o dos semanas, corregir las legítimas y después pasar a `false` en 2-security y en 5-sandboxes a la vez.

Detalle: [2-security](../stages/2-security/README.md).

## La verificación de DLP encontró datos personales en curated

**Síntomas.** La tabla `hallazgos_curated` del dataset `dlp_hallazgos` de `<prefijo>-ai-data` tiene filas, o llega un resumen del disparador `verificar-curated` a Security Command Center. Esa tabla debe estar vacía siempre.

**Revisar.**

```sql
SELECT cl.container_name AS archivo, f.info_type.name AS tipo, COUNT(*) AS hallazgos
FROM `<prefijo>-ai-data.dlp_hallazgos.hallazgos_curated` AS f, UNNEST(f.location.content_locations) AS cl
GROUP BY archivo, tipo
ORDER BY hallazgos DESC
```

Con eso se sabe qué archivos y qué tipo de dato. Revisar en `hallazgos_raw` si el mismo archivo se anonimizó y qué se le escapó.

**Pasos.**

1. Avisar al grupo de seguridad y al dueño de los datos.
2. Sacar el archivo de curated. El bucket guarda versiones anteriores y tiene soft delete de 7 días, así que hay que borrar también las versiones no actuales. Ningún grupo humano escribe en curated: se hace con la cuenta de 4-ai-platform, dueña del proyecto.
3. Ver qué equipos tienen ese prefijo en `data_access` y avisarles; si crearon tablas externas o copias en su sandbox, pedir que las borren.
4. Corregir la causa: agregar el infoType que faltaba a `tipos_info` de [dlp-pipeline](../modules/dlp-pipeline/README.md) o corregir el formato del archivo de origen, con un PR en 4-ai-platform.
5. Volver a subir el archivo a raw para que la siguiente corrida lo anonimice, y confirmar que la siguiente verificación deja `hallazgos_curated` sin filas nuevas.

## Solicitud de cuota de GPU

**Síntomas.** Un equipo pide más de 4 L4, más de 1 A100, o cualquier H100 o TPU. Sin `accelerator_approval`, la política rechaza su PR.

**Revisar.**

- Que el presupuesto del equipo alcance para lo que pide (precio por hora por el uso esperado).
- Que la región tenga el acelerador: `gcloud compute accelerator-types list --filter="zone~us-central1"`.
- Para TPU: que el tamaño sea 1, 4, 8, 16, 32, 64, 128 o 256 chips.

**Pasos.**

1. Si se aprueba, darle al líder una referencia (el número del issue de la solicitud) para `accelerator_approval`.
2. GPU: el PR del equipo sube `gpu_quota` y, con el apply, 5-sandboxes crea las preferencias de cuota de Cloud Quotas (bajo demanda y Spot). Si superan lo que Google ya da al proyecto, Google las revisa; el estado se ve en la consola de Cloud Quotas del proyecto.
3. TPU: la cuota no la fija Terraform. Pedirla a mano en Cloud Quotas del proyecto del sandbox (servicio `tpu.googleapis.com`, región del sandbox) antes del PR, y esperar la aprobación de Google.
4. Si Google niega o reduce la cuota, avisar al equipo y bajar `gpu_quota` con otro PR para que el archivo diga lo que de verdad tiene.

Detalle: [project-factory](../modules/project-factory/README.md#cuotas-de-gpu) y [`policies/README.md`](../policies/README.md).

## Alta de un líder de equipo

**Síntomas.** Un equipo nuevo quiere su primer sandbox, o cambia el líder de un equipo.

**Pasos.**

1. Crear en Cloud Identity el grupo del equipo (`owner_group`) y uno por perfil que vaya a usar (`cientifico_datos`, `ingeniero_ml`, `revisor`), con sus miembros.
2. Crear en GitHub el equipo `@redesAura/lider-<equipo>` con el líder (y un suplente), y darle permiso de escritura en el repositorio: CODEOWNERS ignora a quien no puede escribir.
3. PR que agrega la línea del equipo al final de [`.github/CODEOWNERS`](../.github/CODEOWNERS), después de la regla de `/stages/5-sandboxes/` (gana la última que coincide):
   ```
   /stages/5-sandboxes/teams/<equipo>.yaml   @redesAura/lider-<equipo>
   ```
   Lo aprueba plataforma, porque toca `.github/`.
4. Decirle al líder qué `subnet_index` está libre y enviarle la [guía para equipos](guia-equipos.md).

Para un cambio de líder basta con actualizar los miembros del equipo de GitHub y del `owner_group`. Detalle: [`teams/README.md`](../stages/5-sandboxes/teams/README.md#cómo-pido-un-sandbox).
