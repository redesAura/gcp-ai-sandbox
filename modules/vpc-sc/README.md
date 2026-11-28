# vpc-sc

Perímetro de VPC Service Controls con su access policy (la crea si no se pasa una), un access level opcional para las IP corporativas y reglas de ingreso y egreso. Lo usa `2-security` alrededor de los proyectos de IA, datos, `security`, `net-hub` y `logging`.

Los proyectos que se agregan después (cada sandbox) los mete `5-sandboxes` con su propio recurso de membresía. Por eso el perímetro ignora los cambios en su lista de recursos: si no, cada apply de `2-security` sacaría a los sandboxes.

Con `modo_prueba = true` la configuración queda en dry-run: registra las violaciones en los logs sin bloquear nada, útil para ver qué se rompería antes de activarlo.

## Entradas

| Variable | Descripción |
|---|---|
| `org_id` | Organización |
| `access_policy_id` | Access policy existente; `null` crea una |
| `nombre`, `descripcion` | Nombre (letras, números y guion bajo) y descripción del perímetro |
| `recursos` | Clave => número de proyecto dentro del perímetro |
| `servicios_restringidos` | APIs protegidas |
| `servicios_accesibles_vpc` | APIs que se pueden llamar desde las redes del perímetro; por defecto solo las restringidas |
| `rangos_ip_permitidos` | IP públicas corporativas que reciben un access level |
| `modo_prueba` | `true` para dry-run |
| `reglas_ingreso`, `reglas_egreso` | Reglas por identidad, servicio y recurso de destino |

## Salidas

`access_policy_id`, `perimetro` (nombre del perímetro, para agregar proyectos) y `nivel_acceso`.
