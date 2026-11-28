# 3-networks

Esta etapa arma la red hub-and-spoke de la landing zone. Las dos VPC viven en el proyecto `net-hub` que crea `1-org`, y `net-hub` queda como host de Shared VPC para todos los proyectos de `ai-sandbox`. Los proyectos de servicio se unen en `4-ai-platform` y `5-sandboxes`.

Se aplica con la cuenta `sa-3-networks` y el estado vive en `gs://redesaura-tfstate/3-networks/`:

```
terraform init -backend-config="bucket=redesaura-tfstate"
terraform plan -var-file=terraform.tfvars
```

Los valores de entrada salen de los outputs de `1-org` y `2-security`; [`terraform.tfvars.example`](terraform.tfvars.example) dice de dónde sale cada uno.

## Cómo queda la red

```
on-premises (172.16.0.0/16)
  └── HA VPN, 2 túneles BGP ── vpc-hub (snet-hub-usc1, snet-hub-use4, DNS de entrada)
                                   │
                              hub NCC (mesh)
                                   │
                               vpc-spoke (snet-ai-platform-usc1/use4, snet-ai-data-usc1,
                                          PSA, PSC, Cloud NAT en las dos regiones)
```

- **[`modules/network-hub`](../../modules/network-hub)**: VPC hub, hub de NCC, zonas DNS privadas, reenvío a on-premises desde el hub (la spoke lo resuelve por peering DNS) y política DNS de entrada.
- **[`modules/network-spoke`](../../modules/network-spoke)**: VPC spoke con las subredes de la plataforma, Private Service Access, el endpoint PSC, Cloud NAT en `us-central1` y `us-east4` y reglas deny que aíslan los sandboxes entre sí y de `snet-ai-data-usc1`.
- **[`modules/hybrid-connectivity`](../../modules/hybrid-connectivity)**: HA VPN con dos túneles en `us-central1`, ASN `64512` y peer `65001`. Solo se crea con `habilitar_vpn = true`.

Los CIDR salen de [`docs/plan-ip.md`](../../docs/plan-ip.md) y están en `main.tf`. Al planear, la etapa revisa que ningún rango del plan (subredes, secundarios, PSA, PSC, reservas, bloques de sandboxes y on-premises) se traslape. Si hay un traslape, el plan falla.

## Por qué el endpoint PSC está en la spoke

El plan original lo centralizaba en el hub. NCC puede propagar endpoints PSC entre spokes con `export_psc`, pero eso cubre endpoints de servicios publicados y de APIs regionales. La propagación de endpoints de APIs globales de Google es otra opción, todavía en preview, que el proveedor 6.50 no expone. Por eso el endpoint (`10.255.255.10`, paquete `vpc-sc`) vive en la spoke, junto a las cargas que lo usan.

El hub y on-premises no tienen ruta a ese endpoint. Por eso las zonas de `googleapis.com`, `pkg.dev` y `gcr.io` existen dos veces: la que ve la spoke resuelve al endpoint PSC, y la que ve el hub (y on-premises, a través de la política DNS de entrada) resuelve al VIP `restricted.googleapis.com`. El hub tiene una ruta a ese VIP y la VPN lo anuncia.

## VPN

Queda apagada hasta conocer las dos IP públicas on-premises y cargar la PSK en el secreto `vpn-psk` de `2-security`. Para encenderla hay que definir `habilitar_vpn = true`, `ips_peer_vpn` y `secreto_psk_vpn`. Las variables validan que las dos IP sean IPv4 distintas y que el secreto exista. El router anuncia las subredes del hub y, como rangos personalizados, las de la spoke con sus secundarios, el VIP restricted y `35.199.192.0/19`, el rango desde el que Cloud DNS reenvía consultas a on-premises. Los bloques de sandboxes no se anuncian, así que on-premises no tiene ruta hacia los equipos. Tampoco se anuncia el endpoint PSC: el hub no tiene ruta hacia él, y on-premises usa el VIP restricted. El rango PSA tampoco se anuncia porque NCC no propaga las rutas del peering de servicios: los servicios con PSA (Vector Search) no se alcanzan desde on-premises.

## Salidas

Las del contrato en [`docs/contratos-entre-etapas.md`](../../docs/contratos-entre-etapas.md): `proyecto_host`, `red_hub`, `red_spoke`, `subredes`, `rango_psa`, `rangos_control_plane_gke`, `bloque_sandboxes` e `ip_psc_apis`.
