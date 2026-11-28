# gke-gpu

Clúster regional de GKE para entrenamiento e inferencia con GPU. `4-ai-platform` lo usa para crear el clúster compartido en `<prefijo>-ai-platform`, sobre la subred `snet-ai-platform-usc1` de la Shared VPC de `net-hub`.

## Qué crea

- Un clúster privado: nodos sin IP pública y control plane solo con endpoint privado en el `/28` reservado (`10.10.40.0/28` en us-central1). Al endpoint IP solo llegan las redes de `redes_autorizadas`, también desde la región alterna (acceso global).
- Endpoint DNS del control plane (`gke-<id>.<región>.gke.goog`). No depende de la red de origen: lo controlan IAM (`container.clusters.get` y los roles de GKE) y el perímetro de VPC-SC, que restringe `container.googleapis.com`. Se usa con `gcloud container clusters get-credentials <clúster> --region <región> --dns-endpoint`.
- VPC-native con los rangos secundarios de pods y services de la subred, Workload Identity, Dataplane V2, nodos blindados (shielded) y canal de versiones `REGULAR`.
- Los secretos de etcd se cifran con la llave CMEK de compute. No hay una llave aparte para GKE, así que la misma llave cifra etcd y los discos de arranque de todos los nodos.
- Sin node pool por defecto. En su lugar hay un pool `sistema` (`e2-standard-4`, de 1 a 3 nodos) para los componentes del clúster.
- Un node pool por cada entrada de `gpu_node_pools`. Escalan desde 0, son Spot por defecto e instalan los drivers de GPU solos. GKE les pone el taint `nvidia.com/gpu=present:NoSchedule` a los pools con acelerador, así que en ellos solo corren pods que piden GPU.
- Una cuenta de servicio para los nodos con los roles mínimos: escribir logs y métricas, leer métricas, escribir metadatos de recursos y leer de Artifact Registry.

`min` y `max` son totales del pool, no por zona. Con `location_policy = ANY`, el autoscaler busca capacidad Spot en cualquier zona de la región.

## Pools de GPU

Por defecto:

| Pool | Máquina | GPU | Máx. nodos |
|---|---|---|---|
| `l4` | `g2-standard-8` | `nvidia-l4` | 8 |
| `a100` | `a2-highgpu-1g` | `nvidia-tesla-a100` | 2 |

H100 no viene por defecto porque necesita cuota aprobada. Cuando la haya, se agrega desde la variable:

```hcl
gpu_node_pools = {
  h100 = {
    machine_type      = "a3-highgpu-8g"
    accelerator_type  = "nvidia-h100-80gb"
    accelerator_count = 8
    max               = 1
    zonas             = ["us-central1-a"]
  }
}
```

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto de servicio del clúster |
| `nombre` | Nombre del clúster, de 5 a 24 caracteres |
| `region` | Región |
| `red`, `subred` | self_link de la VPC y la subred en el proyecto host |
| `rango_pods`, `rango_services` | Nombres de los rangos secundarios |
| `rango_control_plane` | CIDR `/28` del control plane |
| `redes_autorizadas` | nombre => CIDR interno con acceso al control plane |
| `llave_compute` | ID de la llave CMEK de compute (`llaves_cmek[region]["compute"]` de 2-security) |
| `gpu_node_pools` | Pools de GPU (ver arriba). `min` debe ser >= 0 y `max` >= `min` |
| `canal_versiones` | `REGULAR` por defecto |
| `proteccion_borrado` | `true` por defecto |
| `etiquetas` | Deben incluir team, owner, cost_center, expires y managed_by |

## Salidas

`nombre`, `id`, `region`, `cuenta_nodos` y `endpoint` (IP privada del control plane, marcada como sensible).

## Requisitos fuera del módulo

Como la red es de otro proyecto, el agente de servicio de GKE del proyecto (`service-<número>@container-engine-robot.iam.gserviceaccount.com`) necesita `roles/container.hostServiceAgentUser` en `net-hub` y `roles/compute.networkUser` sobre la subred, igual que `<número>@cloudservices.gserviceaccount.com`. El agente de GKE y el de compute también necesitan `cryptoKeyEncrypterDecrypter` sobre la llave de compute; eso ya lo da `2-security`.
