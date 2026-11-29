"""Apaga GPU, TPU, Workbench, endpoints y trabajos de Vertex AI de un sandbox cuando su
presupuesto llega al 100 % o cuando una alerta de Cloud Monitoring avisa de una GPU ociosa."""

import base64
import json
import os
import re
import time

import functions_framework

PROYECTO_VALIDO = re.compile(r"^[a-z][a-z0-9-]{4,28}[a-z0-9]$")
# Tipos de máquina que traen GPU integradas aunque guest_accelerators venga vacío
PREFIJOS_MAQUINA_GPU = ("a2-", "a3-", "a4-", "g2-", "g4-")
# Nodos de GKE: los maneja su grupo de instancias, se apagan bajando el node pool a cero
ETIQUETAS_NODO_GKE = ("goog-gke-node", "goog-k8s-cluster-name")
ESTADOS_WORKBENCH_ENCENDIDO = ("ACTIVE", "STARTING", "PROVISIONING", "INITIALIZING")
ESTADOS_TRABAJO_ACTIVO = ("JOB_STATE_QUEUED", "JOB_STATE_PENDING", "JOB_STATE_RUNNING")
ESTADOS_PIPELINE_ACTIVO = ("PIPELINE_STATE_QUEUED", "PIPELINE_STATE_PENDING", "PIPELINE_STATE_RUNNING")


def registrar(severidad, mensaje, **campos):
    print(json.dumps({"severity": severidad, "message": mensaje, **campos}, default=str), flush=True)


def es_sandbox(proyecto):
    """Solo se actúa sobre proyectos de sandbox, aunque el mensaje nombre otro proyecto."""
    prefijo = os.environ.get("PREFIJO_SANDBOX", "")
    return bool(prefijo) and str(proyecto or "").startswith(prefijo)


def regiones_vertex():
    return [r.strip() for r in os.environ.get("REGIONES_VERTEX", "us-central1").split(",") if r.strip()]


class Clientes:
    """Clientes de las APIs de Google; se crean solo cuando se usan."""

    def __init__(self):
        self._cache = {}

    def _obtener(self, llave, fabrica):
        if llave not in self._cache:
            self._cache[llave] = fabrica()
        return self._cache[llave]

    @property
    def compute(self):
        from google.cloud import compute_v1

        return self._obtener("compute", compute_v1.InstancesClient)

    @property
    def workbench(self):
        from google.cloud import notebooks_v2

        return self._obtener("workbench", notebooks_v2.NotebookServiceClient)

    @property
    def gke(self):
        from google.cloud import container_v1

        return self._obtener("gke", container_v1.ClusterManagerClient)

    @property
    def tpu(self):
        from google.cloud import tpu_v2

        return self._obtener("tpu", tpu_v2.TpuClient)

    def _vertex(self, servicio, region):
        from google.cloud import aiplatform_v1

        return self._obtener(
            f"{servicio}/{region}",
            lambda: getattr(aiplatform_v1, servicio)(client_options={"api_endpoint": f"{region}-aiplatform.googleapis.com"}),
        )

    def endpoints(self, region):
        return self._vertex("EndpointServiceClient", region)

    def trabajos(self, region):
        return self._vertex("JobServiceClient", region)

    def pipelines(self, region):
        return self._vertex("PipelineServiceClient", region)


def leer_mensaje(cloud_event):
    """Devuelve el JSON del mensaje de Pub/Sub, o None si no se puede leer."""
    try:
        datos = cloud_event.data["message"]["data"]
        return json.loads(base64.b64decode(datos).decode("utf-8"))
    except (KeyError, TypeError, ValueError):
        return None


def nombre_corto(recurso):
    return str(recurso).rstrip("/").split("/")[-1]


def tiene_gpu(instancia):
    if list(getattr(instancia, "guest_accelerators", []) or []):
        return True
    return nombre_corto(getattr(instancia, "machine_type", "")).startswith(PREFIJOS_MAQUINA_GPU)


def es_nodo_gke(instancia):
    etiquetas = dict(getattr(instancia, "labels", {}) or {})
    return any(e in etiquetas for e in ETIQUETAS_NODO_GKE)


def detener_vms_gpu(clientes, proyecto):
    acciones = []
    for zona, lista in clientes.compute.aggregated_list(request={"project": proyecto}):
        for instancia in getattr(lista, "instances", []) or []:
            if instancia.status != "RUNNING" or not tiene_gpu(instancia) or es_nodo_gke(instancia):
                continue
            zona_corta = nombre_corto(zona)
            clientes.compute.stop(project=proyecto, zone=zona_corta, instance=instancia.name)
            acciones.append(f"vm detenida: {zona_corta}/{instancia.name}")
    return acciones


def detener_workbench(clientes, proyecto):
    acciones = []
    for instancia in clientes.workbench.list_instances(parent=f"projects/{proyecto}/locations/-"):
        if getattr(instancia.state, "name", str(instancia.state)) not in ESTADOS_WORKBENCH_ENCENDIDO:
            continue
        clientes.workbench.stop_instance(request={"name": instancia.name})
        acciones.append(f"workbench detenido: {instancia.name}")
    return acciones


def pool_tiene_gpu(pool):
    config = pool.config
    if list(getattr(config, "accelerators", []) or []):
        return True
    return getattr(config, "machine_type", "").startswith(PREFIJOS_MAQUINA_GPU)


def esperar_operacion_gke(clientes, proyecto, ubicacion, operacion, dormir, intentos=30):
    nombre = f"projects/{proyecto}/locations/{ubicacion}/operations/{operacion.name}"
    for _ in range(intentos):
        if getattr(operacion.status, "name", str(operacion.status)) == "DONE":
            return
        dormir(10)
        operacion = clientes.gke.get_operation(name=nombre)
    raise TimeoutError(f"la operación {nombre} no terminó")


def escalar_gke_a_cero(clientes, proyecto, dormir=time.sleep):
    acciones = []
    respuesta = clientes.gke.list_clusters(parent=f"projects/{proyecto}/locations/-")
    for cluster in respuesta.clusters:
        for pool in cluster.node_pools:
            if not pool_tiene_gpu(pool):
                continue
            nombre = f"projects/{proyecto}/locations/{cluster.location}/clusters/{cluster.name}/nodePools/{pool.name}"
            # Con el autoescalador activo, el pool volvería a crecer si hay pods pendientes
            if pool.autoscaling.enabled:
                operacion = clientes.gke.set_node_pool_autoscaling(request={"name": nombre, "autoscaling": {"enabled": False}})
                esperar_operacion_gke(clientes, proyecto, cluster.location, operacion, dormir)
            # La API no expone el tamaño actual; redimensionar a cero un pool vacío no cambia nada
            clientes.gke.set_node_pool_size(request={"name": nombre, "node_count": 0})
            acciones.append(f"node pool a cero: {cluster.name}/{pool.name}")
    return acciones


def retirar_modelos(clientes, proyecto):
    acciones = []
    for region in regiones_vertex():
        servicio = clientes.endpoints(region)
        for endpoint in servicio.list_endpoints(parent=f"projects/{proyecto}/locations/{region}"):
            ids = [m.id for m in endpoint.deployed_models]
            for i, id_modelo in enumerate(ids):
                restantes = ids[i + 1 :]
                # Un modelo con tráfico no se puede retirar; el tráfico pasa al último que queda
                trafico = {restantes[-1]: 100} if restantes else None
                servicio.undeploy_model(endpoint=endpoint.name, deployed_model_id=id_modelo, traffic_split=trafico)
                acciones.append(f"modelo retirado: {endpoint.name}/{id_modelo}")
    return acciones


def nombre_estado(estado):
    return getattr(estado, "name", str(estado))


def detener_tpus(clientes, proyecto):
    """Detiene las TPU VM encendidas en las zonas de las regiones permitidas."""
    acciones = []
    regiones = regiones_vertex()
    ubicaciones = clientes.tpu.list_locations(request={"name": f"projects/{proyecto}"}).locations
    for ubicacion in ubicaciones:
        zona = ubicacion.location_id
        if not any(zona.startswith(f"{region}-") for region in regiones):
            continue
        for nodo in clientes.tpu.list_nodes(parent=f"projects/{proyecto}/locations/{zona}"):
            if nombre_estado(nodo.state) != "READY":
                continue
            clientes.tpu.stop_node(request={"name": nodo.name})
            acciones.append(f"tpu detenida: {nodo.name}")
    return acciones


def cancelar_trabajos_vertex(clientes, proyecto):
    """Cancela los trabajos de entrenamiento, ajuste de hiperparámetros y pipelines en curso."""
    acciones = []
    for region in regiones_vertex():
        padre = f"projects/{proyecto}/locations/{region}"
        trabajos = clientes.trabajos(region)
        pipelines = clientes.pipelines(region)
        tipos = [
            ("custom job", trabajos.list_custom_jobs, trabajos.cancel_custom_job, ESTADOS_TRABAJO_ACTIVO),
            ("tuning job", trabajos.list_hyperparameter_tuning_jobs, trabajos.cancel_hyperparameter_tuning_job, ESTADOS_TRABAJO_ACTIVO),
            ("pipeline", pipelines.list_pipeline_jobs, pipelines.cancel_pipeline_job, ESTADOS_PIPELINE_ACTIVO),
        ]
        for tipo, listar, cancelar, activos in tipos:
            for trabajo in listar(parent=padre):
                if nombre_estado(trabajo.state) not in activos:
                    continue
                cancelar(name=trabajo.name)
                acciones.append(f"{tipo} cancelado: {trabajo.name}")
    return acciones


def apagar_proyecto(clientes, proyecto, dormir=time.sleep):
    pasos = {
        "vms_gpu": lambda: detener_vms_gpu(clientes, proyecto),
        "tpu": lambda: detener_tpus(clientes, proyecto),
        "workbench": lambda: detener_workbench(clientes, proyecto),
        "gke": lambda: escalar_gke_a_cero(clientes, proyecto, dormir),
        "endpoints": lambda: retirar_modelos(clientes, proyecto),
        "trabajos_vertex": lambda: cancelar_trabajos_vertex(clientes, proyecto),
    }
    acciones, errores = [], []
    for paso, ejecutar in pasos.items():
        try:
            acciones.extend(ejecutar())
        except Exception as error:  # un paso que falla no debe impedir los demás
            if "SERVICE_DISABLED" in str(error):
                # El sandbox no usa ese servicio (su API está apagada), así que no hay nada que detener
                registrar("INFO", "servicio sin activar en el sandbox, nada que detener", proyecto=proyecto, paso=paso)
                continue
            errores.append(f"{paso}: {error}")
            registrar("ERROR", "falló un paso del apagado", proyecto=proyecto, paso=paso, error=str(error))
    return acciones, errores


def proyecto_del_presupuesto(nombre_presupuesto):
    """El nombre visible del presupuesto termina con el ID del proyecto."""
    partes = str(nombre_presupuesto or "").split()
    if partes and PROYECTO_VALIDO.match(partes[-1]):
        return partes[-1]
    return None


def procesar_presupuesto(mensaje, clientes, dormir):
    try:
        costo = float(mensaje["costAmount"])
        presupuesto = float(mensaje["budgetAmount"])
    except (KeyError, TypeError, ValueError):
        registrar("WARNING", "aviso de presupuesto sin montos", aviso=mensaje)
        return {"accion": "ignorado", "motivo": "montos invalidos"}
    if presupuesto <= 0:
        return {"accion": "ignorado", "motivo": "presupuesto en cero"}

    proporcion = costo / presupuesto
    proyecto = proyecto_del_presupuesto(mensaje.get("budgetDisplayName"))
    if proporcion < 1:
        registrar("INFO", "presupuesto por debajo del 100 %", proyecto=proyecto, proporcion=round(proporcion, 4))
        return {"accion": "ninguna", "proyecto": proyecto, "proporcion": proporcion}
    if proyecto is None:
        registrar("ERROR", "presupuesto agotado sin ID de proyecto en el nombre", nombre=mensaje.get("budgetDisplayName"))
        return {"accion": "ignorado", "motivo": "sin proyecto"}
    if not es_sandbox(proyecto):
        registrar("ERROR", "presupuesto de un proyecto que no es sandbox", proyecto=proyecto)
        return {"accion": "ignorado", "motivo": "no es sandbox", "proyecto": proyecto}

    acciones, errores = apagar_proyecto(clientes, proyecto, dormir)
    registrar("WARNING", "presupuesto agotado: apagado ejecutado", proyecto=proyecto, proporcion=round(proporcion, 4), acciones=acciones, errores=errores)
    return {"accion": "apagado", "proyecto": proyecto, "acciones": acciones, "errores": errores}


def procesar_alerta(mensaje, clientes):
    incidente = mensaje["incident"]
    if incidente.get("state") != "open":
        return {"accion": "ninguna", "motivo": "incidente cerrado"}
    recurso = incidente.get("resource") or {}
    etiquetas = recurso.get("labels") or {}
    proyecto, zona, instancia = etiquetas.get("project_id"), etiquetas.get("zone"), etiquetas.get("instance_id")
    if recurso.get("type") != "gce_instance" or not (proyecto and zona and instancia):
        registrar("WARNING", "alerta de GPU ociosa sin instancia identificable", recurso=recurso)
        return {"accion": "ignorado", "motivo": "recurso desconocido"}
    if not es_sandbox(proyecto):
        registrar("ERROR", "alerta de GPU ociosa de un proyecto que no es sandbox", proyecto=proyecto)
        return {"accion": "ignorado", "motivo": "no es sandbox", "proyecto": proyecto}

    # La API de Compute acepta el ID numérico de la instancia en lugar del nombre
    actual = clientes.compute.get(project=proyecto, zone=zona, instance=instancia)
    if actual.status != "RUNNING":
        return {"accion": "ninguna", "motivo": "instancia ya detenida", "proyecto": proyecto}
    if es_nodo_gke(actual):
        return {"accion": "ignorado", "motivo": "nodo de gke", "proyecto": proyecto}
    clientes.compute.stop(project=proyecto, zone=zona, instance=actual.name)
    accion = f"vm detenida: {zona}/{actual.name}"
    registrar("WARNING", "GPU ociosa: instancia detenida", proyecto=proyecto, accion=accion)
    return {"accion": "apagado", "proyecto": proyecto, "acciones": [accion], "errores": []}


def procesar(mensaje, clientes, dormir=time.sleep):
    if not isinstance(mensaje, dict):
        registrar("WARNING", "mensaje ilegible")
        return {"accion": "ignorado", "motivo": "mensaje ilegible"}
    if "costAmount" in mensaje and "budgetAmount" in mensaje:
        return procesar_presupuesto(mensaje, clientes, dormir)
    if isinstance(mensaje.get("incident"), dict):
        return procesar_alerta(mensaje, clientes)
    registrar("WARNING", "mensaje desconocido", llaves=sorted(mensaje))
    return {"accion": "ignorado", "motivo": "mensaje desconocido"}


@functions_framework.cloud_event
def manejar(cloud_event):
    procesar(leer_mensaje(cloud_event), Clientes())
