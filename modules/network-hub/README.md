# network-hub

Crea la VPC hub en el proyecto `net-hub`: la parte de la red que mira hacia on-premises y resuelve DNS. No tiene cargas de trabajo, así que nace sin la ruta por defecto a Internet; la única salida es la ruta al VIP `restricted.googleapis.com` (`199.36.153.4/30`), que es por donde on-premises llega a las APIs de Google a través de la VPN.

Qué crea:

- La VPC (modo custom, enrutamiento global) y sus subredes, todas con Private Google Access y flow logs.
- El hub de Network Connectivity Center (topología mesh) y la VPC hub como spoke de VPC. La VPC spoke y la VPN se unen al mismo hub desde sus módulos.
- Zonas privadas para `googleapis.com`, `pkg.dev`, `gcr.io` y los dominios del proxy de Workbench (`notebooks.cloud.google.com`, `notebooks.googleusercontent.com` y `kernels.googleusercontent.com`, que con VPC-SC deben resolver a IP privadas), en dos versiones con el mismo nombre DNS: la que ve la VPC spoke apunta al endpoint PSC (`ip_psc_apis`) y la que ve el hub apunta al VIP restricted. El endpoint PSC vive en la spoke y el hub no tiene ruta hacia él (ver el README de `3-networks`).
- Si se define `dominio_onprem`: una zona de reenvío a los resolutores on-premises visible solo para el hub (las respuestas vuelven a `35.199.192.0/19` por la VPN del hub) y una zona de peering DNS en la spoke que manda esas consultas al hub.
- Una política DNS de entrada en el hub para que on-premises consulte las zonas privadas, con registro de consultas.
- Las reglas de firewall de VPC a las que delega la política jerárquica de `2-security`: tráfico interno, IAP (`35.235.240.0/20`, tcp 22 y 3389) y health checks (`35.191.0.0/16`, `130.211.0.0/22`).

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto net-hub |
| `prefijo` | Prefijo de nombres (`<prefijo>-vpc-hub`, `<prefijo>-ncc`, ...) |
| `subredes` | nombre => `{ region, cidr }` |
| `rangos_internos` | Rangos que pueden entrar a la VPC |
| `red_spoke` | self_link de la VPC spoke, para la visibilidad de las zonas |
| `ip_psc_apis` | IP del endpoint PSC de la spoke |
| `dominio_onprem`, `resolutores_onprem` | Reenvío DNS a on-premises (opcional) |
| `etiquetas` | Etiquetas obligatorias |

## Salidas

`red` (`{ nombre, id, self_link }`), `subredes`, `hub_ncc` y `zonas_dns`.
