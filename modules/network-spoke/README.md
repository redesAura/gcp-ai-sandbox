# network-spoke

Crea la VPC spoke en el proyecto `net-hub`. Aquí corren las cargas de IA: GKE, Vertex AI, Dataflow y los sandboxes de cada equipo. Se comparte con los proyectos de `ai-sandbox` por Shared VPC.

Qué crea:

- La VPC (modo custom, enrutamiento global) y sus subredes, con rangos secundarios para GKE donde haga falta. Todas tienen Private Google Access y flow logs, y ninguna da IP externas.
- Private Service Access: el rango reservado y la conexión con `servicenetworking.googleapis.com`, que usan Vector Search y Cloud SQL.
- El endpoint Private Service Connect hacia las APIs de Google con el paquete `vpc-sc`, porque todo está dentro de VPC Service Controls. Solo responde a las APIs que soportan VPC-SC.
- Un Cloud Router y un Cloud NAT por región, con registro. NAT cubre todas las subredes de la región, también las que `5-sandboxes` crea después. NAT no filtra por dominio: eso lo hace la política jerárquica de `2-security`.
- La VPC como spoke del hub de NCC.
- Una política DNS que registra las consultas de la VPC.
- Las reglas de firewall de VPC a las que delega la política jerárquica (interno, IAP y health checks).
- Aislamiento de los sandboxes. Dos reglas deny con registro y prioridad 900 y 910, que se evalúan antes que allow-interno (1000), bloquean el tráfico de `rangos_sandboxes` hacia los mismos bloques (un sandbox no llega a otro) y hacia las subredes de `subredes_sin_acceso_sandbox` con sus rangos secundarios (`snet-ai-data-usc1`: los sandboxes llegan a los datos por las APIs de Google, nunca por la red). Para que un equipo se hable consigo mismo, `5-sandboxes` agrega un allow de su `/22` hacia su `/22` con prioridad menor a 900. Los sandboxes sí llegan a `snet-ai-platform-*` (GKE compartido) y al rango PSA (Vector Search).

Las subredes de los sandboxes, las proxy-only y el `/28` del control plane de GKE no se crean aquí; están reservados en [`docs/plan-ip.md`](../../docs/plan-ip.md).

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto net-hub |
| `prefijo` | Prefijo de nombres (`<prefijo>-vpc-spoke`, ...) |
| `subredes` | nombre => `{ region, cidr, rangos_secundarios }` |
| `regiones_nat` | Regiones con Cloud NAT |
| `rango_psa` | CIDR de Private Service Access |
| `ip_psc_apis` | IP del endpoint PSC |
| `hub_ncc` | ID del hub de NCC |
| `rangos_internos` | Rangos que pueden entrar a la VPC; solo RFC 1918 |
| `rangos_sandboxes` | Bloques de los sandboxes, aislados entre sí |
| `subredes_sin_acceso_sandbox` | Subredes a las que los sandboxes no llegan por la red |
| `etiquetas` | Etiquetas obligatorias |

## Salidas

`red` (`{ nombre, id, self_link }`), `subredes`, `rango_psa` (`{ nombre, cidr }`) e `ip_psc_apis`.
