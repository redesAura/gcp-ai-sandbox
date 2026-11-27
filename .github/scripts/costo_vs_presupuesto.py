"""Compara el costo fijo mensual estimado por Infracost de cada sandbox con su presupuesto.

Supone que 5-sandboxes crea los recursos de cada equipo con for_each por nombre de equipo,
así que la dirección de cada recurso lleva ["<equipo>"]. Termina con error si algún equipo
supera su monthly_budget_usd.
Uso: python costo_vs_presupuesto.py <infracost.json> <carpeta_teams>
"""

import json
import pathlib
import re
import sys

import yaml


def main():
    reporte = json.loads(pathlib.Path(sys.argv[1]).read_text())
    carpeta = pathlib.Path(sys.argv[2])

    costos = {}
    for proyecto in reporte.get("projects", []):
        for r in (proyecto.get("breakdown") or {}).get("resources") or []:
            m = re.search(r'\["([a-z0-9-]+)"\]', r.get("name", ""))
            if m and r.get("monthlyCost") is not None:
                costos[m.group(1)] = costos.get(m.group(1), 0.0) + float(r["monthlyCost"])

    excedidos = 0
    for archivo in sorted(carpeta.glob("*.yaml")) + sorted(carpeta.glob("*.yml")):
        datos = yaml.safe_load(archivo.read_text()) or {}
        equipo = datos.get("team", archivo.stem)
        presupuesto = float(datos.get("monthly_budget_usd", 0))
        costo = costos.get(equipo, 0.0)
        estado = "OK"
        if costo > presupuesto:
            estado = "EXCEDE"
            excedidos += 1
            print(f"::error file={archivo}::{equipo}: costo fijo estimado {costo:.2f} USD supera el presupuesto de {presupuesto:.2f} USD")
        print(f"{equipo}: {costo:.2f} / {presupuesto:.2f} USD {estado}")

    sys.exit(1 if excedidos else 0)


if __name__ == "__main__":
    main()
