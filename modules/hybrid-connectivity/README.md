# hybrid-connectivity

Conecta la VPC hub con on-premises por HA VPN. Es la única entrada de los datos on-premises a Google Cloud.

Qué crea:

- Un gateway HA VPN en la región indicada (por defecto `us-central1`) y el gateway externo on-premises con dos IP (`TWO_IPS_REDUNDANCY`).
- Un Cloud Router con ASN `64512` que anuncia las subredes del hub y los rangos de `rangos_anunciados`. Hace falta anunciar a mano lo de la spoke: el router solo anuncia por su cuenta las subredes de su propia VPC.
- Dos túneles IKEv2, uno por interfaz, con sus interfaces de router y sus sesiones BGP: `169.254.0.1/30` con el peer `.2` y `169.254.1.1/30` con el peer `.2`, ASN on-premises `65001`.
- Un spoke híbrido de NCC con los dos túneles, para que las rutas de on-premises lleguen a la VPC spoke.

La llave precompartida se lee de Secret Manager (`secreto_psk`, la salida `secretos["vpn-psk"]` de `2-security`) y nunca aparece en el código. Terraform 1.9 no tiene recursos efímeros, así que la llave sí queda en el estado, que vive cifrado en el bucket de `0-bootstrap`.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto`, `prefijo`, `region` | Dónde y con qué nombres |
| `red` | self_link de la VPC hub |
| `hub_ncc` | ID del hub de NCC |
| `ips_peer` | Las dos IP públicas on-premises; se valida que sean IPv4 y distintas |
| `secreto_psk` | ID del secreto con la PSK |
| `asn_router`, `asn_peer` | `64512` y `65001` por defecto |
| `sesiones_bgp` | Rango `/30` e IP del peer de cada túnel |
| `rangos_anunciados` | CIDR => descripción |
| `etiquetas` | Etiquetas obligatorias |

## Salidas

`gateway`, `tuneles` y `router`.
