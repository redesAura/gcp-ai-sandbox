import base64
import json
import os
import sys
from types import SimpleNamespace
from unittest import mock

import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import main  # noqa: E402

PROYECTO = "redesaura-aisbx-analitica"


@pytest.fixture(autouse=True)
def prefijo_sandbox(monkeypatch):
    monkeypatch.setenv("PREFIJO_SANDBOX", "redesaura-aisbx-")


def estado(nombre):
    return SimpleNamespace(name=nombre)


class ComputeFalso:
    def __init__(self, instancias):
        # zona => lista de instancias
        self.instancias = instancias
        self.stop = mock.Mock(side_effect=self._stop)
        self.get = mock.Mock(side_effect=self._get)

    def aggregated_list(self, request):
        assert request == {"project": PROYECTO}
        return [(f"zones/{z}", SimpleNamespace(instances=lista)) for z, lista in self.instancias.items()]

    def _buscar(self, zone, instance):
        for i in self.instancias[zone]:
            if instance in (i.name, i.id):
                return i
        raise KeyError(instance)

    def _get(self, project, zone, instance):
        return self._buscar(zone, instance)

    def _stop(self, project, zone, instance):
        self._buscar(zone, instance).status = "TERMINATED"


class WorkbenchFalso:
    def __init__(self, instancias):
        self.instancias = instancias
        self.stop_instance = mock.Mock(side_effect=self._stop)

    def list_instances(self, parent):
        assert parent == f"projects/{PROYECTO}/locations/-"
        return self.instancias

    def _stop(self, request):
        next(i for i in self.instancias if i.name == request["name"]).state = estado("STOPPED")


class GkeFalso:
    def __init__(self, clusters):
        self.clusters = clusters
        self.set_node_pool_autoscaling = mock.Mock(side_effect=self._autoscaling)
        self.set_node_pool_size = mock.Mock()
        self.get_operation = mock.Mock(return_value=SimpleNamespace(name="op-1", status=estado("DONE")))

    def list_clusters(self, parent):
        assert parent == f"projects/{PROYECTO}/locations/-"
        return SimpleNamespace(clusters=self.clusters)

    def _autoscaling(self, request):
        nombre_pool = request["name"].split("/")[-1]
        for c in self.clusters:
            for p in c.node_pools:
                if p.name == nombre_pool:
                    p.autoscaling.enabled = request["autoscaling"]["enabled"]
        return SimpleNamespace(name="op-1", status=estado("RUNNING"))


class EndpointsFalso:
    def __init__(self, endpoints):
        self.endpoints = endpoints
        self.undeploy_model = mock.Mock(side_effect=self._undeploy)

    def list_endpoints(self, parent):
        return [e for e in self.endpoints if e.name.startswith(parent + "/")]

    def _undeploy(self, endpoint, deployed_model_id, traffic_split):
        e = next(e for e in self.endpoints if e.name == endpoint)
        e.deployed_models = [m for m in e.deployed_models if m.id != deployed_model_id]


class TpuFalso:
    def __init__(self, zonas):
        # zona => lista de nodos
        self.zonas = zonas
        self.stop_node = mock.Mock(side_effect=self._stop)

    def list_locations(self, request):
        assert request == {"name": f"projects/{PROYECTO}"}
        return SimpleNamespace(locations=[SimpleNamespace(location_id=z) for z in self.zonas])

    def list_nodes(self, parent):
        return self.zonas[parent.split("/")[-1]]

    def _stop(self, request):
        for nodos in self.zonas.values():
            for n in nodos:
                if n.name == request["name"]:
                    n.state = estado("STOPPED")


class TrabajosFalso:
    def __init__(self, custom, tuning):
        self.custom = custom
        self.tuning = tuning
        self.cancel_custom_job = mock.Mock(side_effect=lambda name: self._cancelar(self.custom, name, "JOB_STATE_CANCELLED"))
        self.cancel_hyperparameter_tuning_job = mock.Mock(side_effect=lambda name: self._cancelar(self.tuning, name, "JOB_STATE_CANCELLED"))

    @staticmethod
    def _cancelar(lista, name, final):
        next(t for t in lista if t.name == name).state = estado(final)

    def list_custom_jobs(self, parent):
        return [t for t in self.custom if t.name.startswith(parent + "/")]

    def list_hyperparameter_tuning_jobs(self, parent):
        return [t for t in self.tuning if t.name.startswith(parent + "/")]


class PipelinesFalso:
    def __init__(self, pipelines):
        self.pipelines = pipelines
        self.cancel_pipeline_job = mock.Mock(side_effect=self._cancelar)

    def _cancelar(self, name):
        next(p for p in self.pipelines if p.name == name).state = estado("PIPELINE_STATE_CANCELLED")

    def list_pipeline_jobs(self, parent):
        return [p for p in self.pipelines if p.name.startswith(parent + "/")]


def trabajo(region, tipo, numero, estado_trabajo):
    return SimpleNamespace(name=f"projects/{PROYECTO}/locations/{region}/{tipo}/{numero}", state=estado(estado_trabajo))


def vm(nombre, estado_vm="RUNNING", gpus=0, maquina="n1-standard-8", etiquetas=None, id_vm="1"):
    return SimpleNamespace(
        name=nombre,
        id=id_vm,
        status=estado_vm,
        guest_accelerators=[SimpleNamespace(accelerator_count=1)] * gpus,
        machine_type=f"https://www.googleapis.com/compute/v1/projects/{PROYECTO}/zones/us-central1-a/machineTypes/{maquina}",
        labels=etiquetas or {},
    )


def pool(nombre, gpu=True, autoescalado=True, maquina="g2-standard-8"):
    return SimpleNamespace(
        name=nombre,
        config=SimpleNamespace(accelerators=[SimpleNamespace(accelerator_type="nvidia-l4")] if gpu else [], machine_type=maquina if gpu else "e2-standard-4"),
        autoscaling=SimpleNamespace(enabled=autoescalado),
    )


def endpoint(region, numero, modelos):
    return SimpleNamespace(
        name=f"projects/{PROYECTO}/locations/{region}/endpoints/{numero}",
        deployed_models=[SimpleNamespace(id=m) for m in modelos],
    )


@pytest.fixture
def clientes(monkeypatch):
    monkeypatch.setenv("REGIONES_VERTEX", "us-central1,us-east4")
    compute = ComputeFalso(
        {
            "us-central1-a": [
                vm("vm-l4", gpus=1),
                vm("vm-a2", maquina="a2-highgpu-1g"),
                vm("vm-sin-gpu"),
                vm("vm-apagada", estado_vm="TERMINATED", gpus=1),
                vm("gke-nodo", gpus=1, etiquetas={"goog-gke-node": ""}),
            ],
            "us-east4-b": [vm("vm-h100", maquina="a3-highgpu-8g", id_vm="2")],
        }
    )
    workbench = WorkbenchFalso(
        [
            SimpleNamespace(name=f"projects/{PROYECTO}/locations/us-central1-a/instances/nb-1", state=estado("ACTIVE")),
            SimpleNamespace(name=f"projects/{PROYECTO}/locations/us-central1-a/instances/nb-2", state=estado("STOPPED")),
        ]
    )
    gke = GkeFalso(
        [
            SimpleNamespace(
                name="gke-equipo",
                location="us-central1",
                node_pools=[pool("l4"), pool("sistema", gpu=False), pool("a100-fijo", autoescalado=False, maquina="a2-highgpu-1g")],
            )
        ]
    )
    endpoints = {
        "us-central1": EndpointsFalso([endpoint("us-central1", 1, ["m1", "m2"]), endpoint("us-central1", 2, [])]),
        "us-east4": EndpointsFalso([endpoint("us-east4", 3, ["m3"])]),
    }
    tpu = TpuFalso(
        {
            "us-central1-a": [
                SimpleNamespace(name=f"projects/{PROYECTO}/locations/us-central1-a/nodes/tpu-v5e", state=estado("READY")),
                SimpleNamespace(name=f"projects/{PROYECTO}/locations/us-central1-a/nodes/tpu-parada", state=estado("STOPPED")),
            ],
            "us-east4-a": [SimpleNamespace(name=f"projects/{PROYECTO}/locations/us-east4-a/nodes/tpu-este", state=estado("READY"))],
            # Fuera de las regiones permitidas no se busca
            "europe-west4-a": [SimpleNamespace(name=f"projects/{PROYECTO}/locations/europe-west4-a/nodes/tpu-eu", state=estado("READY"))],
        }
    )
    trabajos = {
        "us-central1": TrabajosFalso(
            custom=[
                trabajo("us-central1", "customJobs", 1, "JOB_STATE_RUNNING"),
                trabajo("us-central1", "customJobs", 2, "JOB_STATE_SUCCEEDED"),
                trabajo("us-central1", "customJobs", 3, "JOB_STATE_PENDING"),
            ],
            tuning=[trabajo("us-central1", "hyperparameterTuningJobs", 4, "JOB_STATE_RUNNING")],
        ),
        "us-east4": TrabajosFalso(custom=[trabajo("us-east4", "customJobs", 5, "JOB_STATE_CANCELLED")], tuning=[]),
    }
    pipelines = {
        "us-central1": PipelinesFalso([trabajo("us-central1", "pipelineJobs", "p1", "PIPELINE_STATE_RUNNING")]),
        "us-east4": PipelinesFalso(
            [trabajo("us-east4", "pipelineJobs", "p2", "PIPELINE_STATE_QUEUED"), trabajo("us-east4", "pipelineJobs", "p3", "PIPELINE_STATE_FAILED")]
        ),
    }
    return SimpleNamespace(
        compute=compute,
        workbench=workbench,
        gke=gke,
        tpu=tpu,
        endpoints=lambda r: endpoints[r],
        trabajos=lambda r: trabajos[r],
        pipelines=lambda r: pipelines[r],
        _endpoints=endpoints,
        _trabajos=trabajos,
        _pipelines=pipelines,
    )


def aviso(costo, presupuesto=3000.0, nombre=PROYECTO):
    return {
        "budgetDisplayName": nombre,
        "alertThresholdExceeded": 1.0,
        "costAmount": costo,
        "costIntervalStart": "2026-11-01T08:00:00Z",
        "budgetAmount": presupuesto,
        "budgetAmountType": "SPECIFIED_AMOUNT",
        "currencyCode": "USD",
    }


def sin_dormir(_):
    pass


def total_llamadas(c):
    return (
        c.compute.stop.call_count
        + c.workbench.stop_instance.call_count
        + c.gke.set_node_pool_autoscaling.call_count
        + c.gke.set_node_pool_size.call_count
        + sum(e.undeploy_model.call_count for e in c._endpoints.values())
        + c.tpu.stop_node.call_count
        + llamadas_cancelar(c)
    )


def llamadas_cancelar(c):
    return (
        sum(t.cancel_custom_job.call_count + t.cancel_hyperparameter_tuning_job.call_count for t in c._trabajos.values())
        + sum(p.cancel_pipeline_job.call_count for p in c._pipelines.values())
    )


@pytest.mark.parametrize("costo", [0, 1500.0, 2400.0, 2999.99])
def test_debajo_del_100_no_hace_nada(clientes, costo):
    resultado = main.procesar(aviso(costo), clientes, sin_dormir)

    assert resultado["accion"] == "ninguna"
    assert total_llamadas(clientes) == 0


@pytest.mark.parametrize("costo", [3000.0, 4500.0])
def test_al_100_o_mas_apaga_todo(clientes, costo):
    resultado = main.procesar(aviso(costo), clientes, sin_dormir)

    assert resultado["accion"] == "apagado"
    assert resultado["proyecto"] == PROYECTO
    assert resultado["errores"] == []

    detenidas = {(c.kwargs["zone"], c.kwargs["instance"]) for c in clientes.compute.stop.call_args_list}
    assert detenidas == {("us-central1-a", "vm-l4"), ("us-central1-a", "vm-a2"), ("us-east4-b", "vm-h100")}

    clientes.workbench.stop_instance.assert_called_once_with(request={"name": f"projects/{PROYECTO}/locations/us-central1-a/instances/nb-1"})

    clientes.gke.set_node_pool_autoscaling.assert_called_once_with(
        request={"name": f"projects/{PROYECTO}/locations/us-central1/clusters/gke-equipo/nodePools/l4", "autoscaling": {"enabled": False}}
    )
    redimensionados = {c.kwargs["request"]["name"].split("/")[-1] for c in clientes.gke.set_node_pool_size.call_args_list}
    assert redimensionados == {"l4", "a100-fijo"}
    assert all(c.kwargs["request"]["node_count"] == 0 for c in clientes.gke.set_node_pool_size.call_args_list)

    usc1 = clientes._endpoints["us-central1"].undeploy_model
    assert [c.kwargs["deployed_model_id"] for c in usc1.call_args_list] == ["m1", "m2"]
    assert usc1.call_args_list[0].kwargs["traffic_split"] == {"m2": 100}
    assert usc1.call_args_list[1].kwargs["traffic_split"] is None
    clientes._endpoints["us-east4"].undeploy_model.assert_called_once()


def test_al_100_detiene_tpus_en_las_regiones_permitidas(clientes):
    resultado = main.procesar(aviso(3000.0), clientes, sin_dormir)

    detenidas = {c.kwargs["request"]["name"].split("/")[-1] for c in clientes.tpu.stop_node.call_args_list}
    assert detenidas == {"tpu-v5e", "tpu-este"}
    assert f"tpu detenida: projects/{PROYECTO}/locations/us-central1-a/nodes/tpu-v5e" in resultado["acciones"]


def test_al_100_cancela_trabajos_de_vertex_en_curso(clientes):
    main.procesar(aviso(3000.0), clientes, sin_dormir)

    usc1 = clientes._trabajos["us-central1"]
    assert [c.kwargs["name"].split("/")[-1] for c in usc1.cancel_custom_job.call_args_list] == ["1", "3"]
    usc1.cancel_hyperparameter_tuning_job.assert_called_once_with(name=f"projects/{PROYECTO}/locations/us-central1/hyperparameterTuningJobs/4")
    assert clientes._trabajos["us-east4"].cancel_custom_job.call_count == 0

    clientes._pipelines["us-central1"].cancel_pipeline_job.assert_called_once_with(name=f"projects/{PROYECTO}/locations/us-central1/pipelineJobs/p1")
    clientes._pipelines["us-east4"].cancel_pipeline_job.assert_called_once_with(name=f"projects/{PROYECTO}/locations/us-east4/pipelineJobs/p2")


def test_nombre_con_prefijo_usa_el_ultimo_token(clientes):
    resultado = main.procesar(aviso(3100.0, nombre=f"Presupuesto {PROYECTO}"), clientes, sin_dormir)

    assert resultado["proyecto"] == PROYECTO


def test_es_idempotente(clientes):
    main.procesar(aviso(3200.0), clientes, sin_dormir)
    for m in (clientes.compute.stop, clientes.workbench.stop_instance, clientes.gke.set_node_pool_autoscaling, clientes.gke.set_node_pool_size):
        m.reset_mock()
    for e in clientes._endpoints.values():
        e.undeploy_model.reset_mock()
    clientes.tpu.stop_node.reset_mock()
    for t in clientes._trabajos.values():
        t.cancel_custom_job.reset_mock()
        t.cancel_hyperparameter_tuning_job.reset_mock()
    for p in clientes._pipelines.values():
        p.cancel_pipeline_job.reset_mock()

    resultado = main.procesar(aviso(3400.0), clientes, sin_dormir)

    assert resultado["accion"] == "apagado"
    assert resultado["errores"] == []
    assert clientes.tpu.stop_node.call_count == 0
    assert llamadas_cancelar(clientes) == 0
    assert clientes.compute.stop.call_count == 0
    assert clientes.workbench.stop_instance.call_count == 0
    assert clientes.gke.set_node_pool_autoscaling.call_count == 0
    assert all(e.undeploy_model.call_count == 0 for e in clientes._endpoints.values())
    # Solo vuelve a pedir tamaño cero, que no cambia un pool ya vacío
    assert all(c.kwargs["request"]["node_count"] == 0 for c in clientes.gke.set_node_pool_size.call_args_list)


def test_un_paso_que_falla_no_detiene_los_demas(clientes):
    clientes.workbench.list_instances = mock.Mock(side_effect=RuntimeError("permiso denegado"))

    resultado = main.procesar(aviso(3000.0), clientes, sin_dormir)

    assert resultado["errores"] and resultado["errores"][0].startswith("workbench:")
    assert clientes.compute.stop.call_count == 3
    assert clientes._endpoints["us-east4"].undeploy_model.call_count == 1
    assert clientes.tpu.stop_node.call_count == 2
    assert llamadas_cancelar(clientes) == 5


def test_tpu_que_falla_no_impide_cancelar_trabajos(clientes):
    clientes.tpu.list_locations = mock.Mock(side_effect=RuntimeError("tpu.googleapis.com no activada"))

    resultado = main.procesar(aviso(3000.0), clientes, sin_dormir)

    assert [e.split(":")[0] for e in resultado["errores"]] == ["tpu"]
    assert llamadas_cancelar(clientes) == 5


def test_un_servicio_sin_activar_no_es_error(clientes):
    desactivada = RuntimeError('403 Kubernetes Engine API has not been used in project p [reason: "SERVICE_DISABLED"]')
    clientes.gke.list_clusters = mock.Mock(side_effect=desactivada)

    resultado = main.procesar(aviso(3000.0), clientes, sin_dormir)

    assert resultado["errores"] == []
    assert clientes.compute.stop.call_count == 3
    assert llamadas_cancelar(clientes) == 5


def test_espera_a_que_termine_la_operacion_de_gke(clientes):
    main.procesar(aviso(3000.0), clientes, sin_dormir)

    clientes.gke.get_operation.assert_called_with(name=f"projects/{PROYECTO}/locations/us-central1/operations/op-1")


def test_presupuesto_agotado_sin_proyecto_en_el_nombre(clientes):
    resultado = main.procesar(aviso(3000.0, nombre="Presupuesto Analitica"), clientes, sin_dormir)

    assert resultado == {"accion": "ignorado", "motivo": "sin proyecto"}
    assert total_llamadas(clientes) == 0


@pytest.mark.parametrize(
    "mensaje",
    [
        None,
        "texto",
        {},
        {"hola": "mundo"},
        {"costAmount": "mucho", "budgetAmount": 100},
        {"costAmount": 10, "budgetAmount": 0, "budgetDisplayName": PROYECTO},
        {"incident": {"state": "open", "resource": {"type": "k8s_node", "labels": {"project_id": PROYECTO}}}},
    ],
)
def test_mensajes_desconocidos_se_ignoran(clientes, mensaje):
    resultado = main.procesar(mensaje, clientes, sin_dormir)

    assert resultado["accion"] == "ignorado"
    assert total_llamadas(clientes) == 0


def incidente(estado_incidente="open", instancia="2"):
    return {
        "version": "1.2",
        "incident": {
            "incident_id": "0.abc",
            "state": estado_incidente,
            "policy_name": "GPU ociosa 60 minutos",
            "resource": {"type": "gce_instance", "labels": {"project_id": PROYECTO, "zone": "us-east4-b", "instance_id": instancia}},
        },
    }


def test_alerta_de_gpu_ociosa_detiene_la_instancia(clientes):
    resultado = main.procesar(incidente(), clientes, sin_dormir)

    assert resultado["accion"] == "apagado"
    clientes.compute.stop.assert_called_once_with(project=PROYECTO, zone="us-east4-b", instance="vm-h100")
    assert clientes.workbench.stop_instance.call_count == 0


def test_alerta_repetida_no_vuelve_a_detener(clientes):
    main.procesar(incidente(), clientes, sin_dormir)
    resultado = main.procesar(incidente(), clientes, sin_dormir)

    assert resultado["accion"] == "ninguna"
    assert clientes.compute.stop.call_count == 1


def test_alerta_cerrada_no_hace_nada(clientes):
    resultado = main.procesar(incidente("closed"), clientes, sin_dormir)

    assert resultado["accion"] == "ninguna"
    assert total_llamadas(clientes) == 0


def test_lee_el_mensaje_de_pubsub():
    datos = base64.b64encode(json.dumps(aviso(10.0)).encode()).decode()
    evento = SimpleNamespace(data={"message": {"data": datos, "attributes": {"billingAccountId": "ABCDEF-012345-6789AB"}}})

    assert main.leer_mensaje(evento)["costAmount"] == 10.0


def test_mensaje_de_pubsub_corrupto():
    evento = SimpleNamespace(data={"message": {"data": "no-es-base64-json"}})

    assert main.leer_mensaje(evento) is None


def test_presupuesto_de_otro_proyecto_se_ignora(clientes):
    resultado = main.procesar(aviso(5000.0, nombre="presupuesto redesaura-ai-platform"), clientes, sin_dormir)
    assert resultado["accion"] == "ignorado"
    assert resultado["motivo"] == "no es sandbox"
    assert total_llamadas(clientes) == 0


def test_alerta_de_otro_proyecto_se_ignora(clientes):
    mensaje = incidente()
    mensaje["incident"]["resource"]["labels"]["project_id"] = "redesaura-ai-platform"
    resultado = main.procesar(mensaje, clientes, sin_dormir)
    assert resultado["motivo"] == "no es sandbox"
    assert total_llamadas(clientes) == 0


def test_sin_prefijo_configurado_no_se_apaga_nada(clientes, monkeypatch):
    monkeypatch.delenv("PREFIJO_SANDBOX")
    resultado = main.procesar(aviso(5000.0), clientes, sin_dormir)
    assert resultado["motivo"] == "no es sandbox"
