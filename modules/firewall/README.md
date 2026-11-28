# firewall

Política de firewall jerárquica con sus reglas y las carpetas donde se aplica. Lo usa `2-security` para la política de los sandboxes: se crea a nivel organización y se asocia a `ai-sandbox` y a `common`, porque con Shared VPC Google aplica las políticas de los ancestros del proyecto host (`net-hub`).

Cada regla tiene una prioridad distinta, también entre ingreso y egreso, porque la prioridad identifica a la regla dentro de la política. Las acciones posibles son `allow`, `deny` y `goto_next` (delegar en el firewall de la VPC).

## Entradas

| Variable | Descripción |
|---|---|
| `nombre` | Nombre corto de la política |
| `padre` | Dueño de la política, `folders/<id>` u `organizations/<id>` |
| `descripcion` | Descripción |
| `asociaciones` | Nombre => carpeta u organización donde se aplica |
| `reglas` | Mapa de reglas: prioridad, dirección, acción, rangos o FQDN de origen y destino, listas de amenazas, protocolos y si se registra |

## Salidas

`id` y `nombre` de la política.
