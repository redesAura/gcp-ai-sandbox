# 0-bootstrap

Primera etapa: crea lo mínimo para que el resto de la landing zone se aplique desde GitHub Actions sin llaves de cuentas de servicio. La aplica una persona a mano, una sola vez; el pipeline nunca la aplica.

> Igual que el resto del repo, esta etapa **no se despliega**. Solo se valida con `terraform validate` y `terraform test` con `mock_provider`.

## Qué crea

| Archivo | Recursos |
|---|---|
| `main.tf` | Carpeta `bootstrap` bajo la organización y el proyecto semilla `<prefijo>-seed`, sin red por defecto, con las APIs que usan las etapas y logs de auditoría de lectura y escritura. Las llamadas a nivel organización o carpeta de las etapas, y las de presupuestos y cuotas de 5-sandboxes, se cobran a este proyecto |
| `kms.tf` | Key ring `<prefijo>-tfstate` y llave `tfstate` (rotación cada 90 días) en la región principal; el agente de Cloud Storage de la semilla puede usarla |
| `state.tf` | Bucket de estado `<prefijo>-tfstate`: CMEK con la llave `tfstate`, versionado, acceso uniforme y sin acceso público |
| `iam.tf` | Por cada etapa, una cuenta que aplica (`sa-<etapa>`) con sus roles de organización y una cuenta de solo lectura para los plan de los PR y el drift (`sa-plan-<etapa>`, con `viewer`, `iam.securityReviewer`, `orgpolicy.policyViewer` y `accesscontextmanager.policyReader`). En el bucket, cada cuenta solo ve el prefijo de su etapa: la que aplica lo escribe, la de plan solo lo lee. `sa-5-sandboxes` y `sa-plan-5-sandboxes` tienen `serviceusage.serviceUsageConsumer` en la semilla para usarla como proyecto de cuota de las APIs de presupuestos y cuotas |
| `wif.tf` | Pool y proveedor de Workload Identity Federation para GitHub, que solo acepta tokens de `github_org/github_repo` |

Los roles que una etapa solo necesita en un proyecto de `common` o en una carpeta no se dan aquí, sino en `1-org`, que es quien crea esos proyectos y carpetas.

### Cuentas y environments de GitHub

Cada cuenta solo se puede usar desde un job que corre en un environment de GitHub. Las reglas del environment (aprobadores, solo `main`) las aplica GitHub aunque un PR cambie los workflows:

| Cuenta | Environment | Condición de WIF |
|---|---|---|
| `sa-<etapa>` | `<etapa>` | `attribute.env_ref = <etapa>@refs/heads/main`: el environment de la etapa y la rama `main` |
| `sa-plan-<etapa>` | `plan` | `attribute.environment = plan`: el plan de un PR, después de que un mantenedor lo aprueba |
| `sa-plan-<etapa>` | `drift` | `attribute.env_ref = drift@refs/heads/main`: la detección de drift diaria |

Los environments `plan`, `drift` y uno por etapa deben existir con sus aprobadores antes de activar el pipeline.

## Cómo se aplica

Requiere una persona con `roles/resourcemanager.organizationAdmin`, `roles/resourcemanager.folderCreator` y `roles/resourcemanager.projectCreator` en la organización, y `roles/billing.admin` en la cuenta de facturación.

```bash
cd stages/0-bootstrap
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform apply
terraform output -json
```

La primera vez el estado es local (`terraform.tfstate`), porque el bucket donde debe vivir todavía no existe.

### Mover el estado al bucket

Después del primer apply conviene mover el estado al bucket que acaba de crearse, para no depender de una copia en una laptop:

`backend.tf` ya está en el repositorio porque el estado de la organización actual vive en el bucket. En un despliegue desde cero, renombra `backend.tf` a `backend.tf.off` para el primer apply y vuelve a ponerle su nombre antes de migrar:

1. `backend.tf` en esta carpeta:

   ```hcl
   terraform {
     backend "gcs" {
       prefix = "0-bootstrap"
     }
   }
   ```

2. Migrar el estado:

   ```bash
   terraform init -migrate-state -backend-config="bucket=<prefijo>-tfstate"
   ```

3. Confirmar que `terraform plan` no muestra cambios y borrar el `terraform.tfstate` local.

Ninguna cuenta del pipeline puede leer ni escribir el prefijo `0-bootstrap/`: las condiciones de IAM del bucket solo dejan a cada cuenta su propio prefijo. Los cambios posteriores a esta etapa los sigue aplicando a mano una persona con acceso al bucket.

## Entradas

| Variable | Descripción |
|---|---|
| `org_id` | ID numérico de la organización |
| `billing_account` | Cuenta de facturación, `XXXXXX-XXXXXX-XXXXXX` |
| `prefijo_empresa` | De 3 a 10 caracteres en minúsculas; nombra la semilla, el bucket y el key ring |
| `region` | `us-central1` (por defecto) o `us-east4`; región del bucket y de la llave |
| `github_org`, `github_repo` | Repositorio que puede usar las cuentas por WIF |
| `owner`, `cost_center` | Etiquetas; `plataforma` y `ti-ia` por defecto |
| `etapas` | Etapas con cuenta; por defecto `1-org`, `2-security`, `3-networks`, `4-ai-platform` y `5-sandboxes` |

Ver [`terraform.tfvars.example`](terraform.tfvars.example).

## Salidas

| Salida | Para |
|---|---|
| `proyecto_semilla` | ID de la semilla; `proyecto_cuota` de 5-sandboxes |
| `bucket_estado` | Bucket del estado de las etapas 1 a 5 (`-backend-config="bucket=..."`) y variable `TF_STATE_BUCKET` del pipeline |
| `cuentas_por_etapa` | Etapa => correo de la cuenta que aplica; `cuentas_pipeline` de 1-org y 2-security, `cuenta_sandboxes` de 4-ai-platform y variable `CUENTAS_POR_ETAPA` |
| `cuentas_plan_por_etapa` | Etapa => correo de la cuenta de solo lectura; `cuentas_plan` de 2-security y variable `CUENTAS_PLAN_POR_ETAPA` |
| `proveedor_wif` | Nombre completo del proveedor de WIF; variable `WIF_PROVIDER` |

## Cómo probar

```bash
cd stages/0-bootstrap
terraform init -backend=false
terraform validate
terraform test          # 10 passed, 0 failed
```
