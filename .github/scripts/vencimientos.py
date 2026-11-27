"""Revisa la fecha de expiración de cada archivo de equipo.

Imprime una lista JSON con un elemento por equipo que necesita aviso o borrado:
  aviso: "14" (vence en 14 días o menos), "3" (en 3 días o menos), "vencido"
  borrar: true cuando venció hace 7 días o más
  responsables: dueños del archivo según CODEOWNERS (para mencionarlos en el issue)
Uso: python vencimientos.py <carpeta_teams> [AAAA-MM-DD]
"""

import datetime
import fnmatch
import json
import pathlib
import sys

import yaml

DIAS_GRACIA = 7


def fecha(valor):
    if isinstance(valor, datetime.datetime):
        return valor.date()
    if isinstance(valor, datetime.date):
        return valor
    return datetime.date.fromisoformat(str(valor)[:10])


def reglas_codeowners(ruta):
    reglas = []
    if not ruta.exists():
        return reglas
    for linea in ruta.read_text().splitlines():
        linea = linea.strip()
        if not linea or linea.startswith("#"):
            continue
        patron, *duenos = linea.split()
        reglas.append((patron, duenos))
    return reglas


def coincide(patron, archivo):
    anclado = patron.startswith("/")
    patron = patron.lstrip("/")
    if patron == "*":
        return True
    if patron.endswith("/"):
        return archivo.startswith(patron) if anclado else f"/{patron}" in f"/{archivo}"
    if "/" not in patron and not anclado:
        return fnmatch.fnmatch(pathlib.PurePosixPath(archivo).name, patron)
    return fnmatch.fnmatch(archivo, patron)


def duenos(reglas, archivo):
    resultado = []
    for patron, lista in reglas:
        if coincide(patron, archivo):
            resultado = lista
    return resultado


def main():
    carpeta = pathlib.Path(sys.argv[1])
    hoy = fecha(sys.argv[2]) if len(sys.argv) > 2 else datetime.datetime.now(datetime.timezone.utc).date()
    reglas = reglas_codeowners(pathlib.Path(".github/CODEOWNERS"))

    salida = []
    # 5-sandboxes solo lee .yaml y la política rechaza .yml
    for archivo in sorted(carpeta.glob("*.yml")):
        print(f"{archivo}: se ignora, los archivos de equipo usan la extensión .yaml", file=sys.stderr)

    for archivo in sorted(carpeta.glob("*.yaml")):
        datos = yaml.safe_load(archivo.read_text()) or {}
        expira = fecha(datos["expires"])
        dias = (expira - hoy).days
        if dias > 14:
            continue
        if dias > 3:
            aviso = "14"
        elif dias > 0:
            aviso = "3"
        else:
            aviso = "vencido"
        salida.append(
            {
                "equipo": datos.get("team", archivo.stem),
                "archivo": archivo.as_posix(),
                "expira": expira.isoformat(),
                "dias": dias,
                "borrado": (expira + datetime.timedelta(days=DIAS_GRACIA)).isoformat(),
                "owner_group": datos.get("owner_group", ""),
                "aviso": aviso,
                "borrar": dias <= -DIAS_GRACIA,
                "responsables": duenos(reglas, archivo.as_posix()),
            }
        )
    print(json.dumps(salida))


if __name__ == "__main__":
    main()
