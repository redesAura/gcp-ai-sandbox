# workbench

Una instancia de Vertex AI Workbench. La fábrica de sandboxes (`5-sandboxes`) crea una por equipo cuando el equipo tiene `workbench` en `allowed_services`.

## Qué crea

- La instancia con la imagen `workbench-instances` de `cloud-notebooks-managed`, que ya trae JupyterLab, TensorFlow y PyTorch.
- Sin IP pública: solo tiene IP interna en la subred del equipo. JupyterLab se abre por el proxy de Workbench, que queda activo.
- Discos de arranque (150 GB) y de datos (100 GB) cifrados con la llave CMEK de compute.
- VM blindada: arranque seguro, vTPM y monitoreo de integridad.
- Apagado automático después de `minutos_inactividad` sin uso (60 por defecto), con el metadato `idle-timeout-seconds`.
- Terraform ignora `desired_state`: una instancia que detuvo `cost-guard` o el apagado por inactividad sigue detenida después del siguiente apply. La vuelve a encender el equipo desde la consola o con `gcloud workbench instances start`.
- GPU opcional. Si se pide, se instalan los drivers de NVIDIA con el metadato `install-nvidia-driver`. El tipo de máquina debe ser compatible con la GPU: `g2-*` para `NVIDIA_L4`, `a2-highgpu-*` para `NVIDIA_TESLA_A100`, `n1-*` para `NVIDIA_TESLA_T4`.

`google_workbench_instance` no tiene opción de Spot en el proveedor 6.x, así que las instancias son estándar. El costo se controla con el apagado por inactividad.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto del sandbox |
| `nombre` | Nombre de la instancia |
| `zona` | Zona, por ejemplo `us-central1-a` |
| `tipo_maquina` | `e2-standard-4` por defecto. Con `acelerador` debe ser de su familia: `n1-*` para `NVIDIA_TESLA_T4`, `g2-*` para `NVIDIA_L4`, `a2-*` para `NVIDIA_TESLA_A100` y `NVIDIA_A100_80GB`, `a3-*` para `NVIDIA_H100_80GB` |
| `acelerador` | `{ tipo, cantidad }` opcional, por ejemplo `{ tipo = "NVIDIA_L4", cantidad = 1 }` |
| `red`, `subred` | VPC y subred compartidas |
| `llave_compute` | ID de la llave CMEK de compute |
| `cuenta_servicio` | Correo de la cuenta de servicio de la instancia |
| `minutos_inactividad` | 60 por defecto, mínimo 10 |
| `duenos` | Dueño de la instancia (máximo uno); vacío deja la instancia en modo cuenta de servicio |
| `etiquetas` | Deben incluir team, owner, cost_center, expires y managed_by |

## Salidas

`id` y `nombre`.

## Requisitos fuera del módulo

El agente de Workbench del proyecto (`service-<número>@gcp-sa-notebooks.iam.gserviceaccount.com`) y el de compute necesitan `cryptoKeyEncrypterDecrypter` sobre la llave de compute, y el proyecto debe tener `compute.networkUser` sobre la subred del equipo.
