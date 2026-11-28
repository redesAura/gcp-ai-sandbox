# Plan IP de `3-networks`

## Supuestos

- On-premises usa `172.16.0.0/16`; ningún rango de Google Cloud se traslapa con él.
- Se asigna `10.10.0.0/16` a `us-central1` y `10.20.0.0/16` a `us-east4`.
- Hub y spoke son VPC separadas, las dos en el proyecto `net-hub`, unidas por NCC. Sus subredes están dentro del bloque regional común, sin traslaparse entre sí.
- La VPC spoke recibe el rango de Private Service Access `10.10.16.0/20` y el endpoint PSC para APIs de Google (`10.255.255.10/32`). El endpoint vive en la spoke porque NCC no propaga endpoints de APIs globales; el hub y on-prem usan el VIP `restricted.googleapis.com` (`199.36.153.4/30`).
- El dominio y los resolutores DNS on-prem aún no fueron confirmados. Los valores de `terraform.tfvars.example` son ejemplos; el reenvío DNS depende de que HA VPN proporcione conectividad a esos resolutores.
- `3-networks` revisa al planear que ningún rango de este plan se traslape con otro ni con on-prem.

## `us-central1` — `10.10.0.0/16`

| Recurso | CIDR | Uso |
|---|---|---|
| `snet-hub-usc1` | `10.10.0.0/24` | Subred del hub |
| `snet-hub-usc1-proxy` | `10.10.2.0/23` | Proxy-only del hub, reservado; no se crea en esta etapa |
| PSA | `10.10.16.0/20` | Private Service Access de la VPC spoke |
| `snet-ai-platform-usc1` | `10.10.32.0/22` | Nodos y servicios compartidos de la plataforma |
| `gke-services-usc1` | `10.10.36.0/22` | Services de GKE |
| `gke-master-usc1` | `10.10.40.0/28` | Rango reservado para control plane privado; lo consume la etapa del clúster |
| `snet-ai-data-usc1` | `10.10.44.0/24` | Datos y workers de Dataflow |
| `snet-ai-platform-usc1-proxy` | `10.10.48.0/23` | Proxy-only de la VPC spoke, reservado; no se crea en esta etapa |
| `gke-pods-usc1` | `10.10.64.0/19` | Pods del clúster principal |
| Sandboxes | `10.10.128.0/17` | Bloque de los sandboxes: `5-sandboxes` saca un `/22` por equipo con `cidrsubnet("10.10.128.0/17", 5, subnet_index)`, del `10.10.128.0/22` (índice 0) al `10.10.252.0/22` (índice 31) |

## `us-east4` — `10.20.0.0/16`

| Recurso | CIDR | Uso |
|---|---|---|
| `snet-hub-use4` | `10.20.0.0/24` | Subred regional del hub |
| `snet-hub-use4-proxy` | `10.20.2.0/23` | Proxy-only del hub, reservado; no se crea en esta etapa |
| `snet-ai-platform-use4` | `10.20.32.0/22` | Nodos y servicios compartidos del clúster de respaldo |
| `gke-services-use4` | `10.20.36.0/22` | Services de GKE |
| `gke-master-use4` | `10.20.40.0/28` | Rango reservado para control plane privado |
| `snet-ai-platform-use4-proxy` | `10.20.48.0/23` | Proxy-only de la VPC spoke, reservado; no se crea en esta etapa |
| `gke-pods-use4` | `10.20.64.0/20` | Pods del clúster de respaldo |
| Sandboxes | `10.20.128.0/17` | Reservado para recursos de sandbox en la región alterna |

## Rangos globales

- PSC a APIs de Google: `10.255.255.10/32`, en la VPC spoke, con el paquete `vpc-sc`.
- HA VPN: dos túneles en `us-central1`. En `169.254.0.0/30`, Google usa `.1` y el peer on-prem `.2`; el segundo usa `.1` y `.2` dentro de `169.254.1.0/30`. Son enlaces BGP, no subredes VPC.
- ASN de Cloud Router: `64512`; ASN on-prem (supuesto): `65001`. No hay VPN en `us-east4` en este diseño.
- GKE reserva cuatro IP por subred primaria. Se dimensionaron los rangos secundarios de pods bajo la hipótesis del equipo de un `/24` por nodo máximo: `/19` para 32 nodos y `/20` para 16.

## Pendientes de confirmación

1. Confirmar con redes `172.16.0.0/16`, los ASN y los dos rangos BGP /30. HA VPN queda apagada (`habilitar_vpn = false`) hasta conocer las dos IP públicas on-prem y cargar la PSK en el secreto `vpn-psk`.
2. Definir `dominio_onprem` y `resolutores_onprem` con el dominio y los resolutores DNS reales; `corp.empresa.com.` y `172.16.0.53`/`172.16.0.54` en los ejemplos son marcadores, no datos confirmados.
3. El `/28` de `gke-master-*` se reserva para `4-ai-platform`; no se crea como subred en esta etapa.
4. Las subredes de los sandboxes las crea `5-sandboxes` en la VPC spoke, una por equipo según `subnet_index`. `3-networks` ya bloquea el tráfico entre sandboxes y de los sandboxes hacia `snet-ai-data-usc1`; `5-sandboxes` agrega el allow de cada `/22` hacia sí mismo.
5. Verificar los espacios proxy-only asignados desde los bloques que el equipo reportó como libres.
