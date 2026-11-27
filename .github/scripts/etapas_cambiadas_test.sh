#!/usr/bin/env bash
# Prueba local de etapas_cambiadas.sh sobre un repositorio de juguete. Solo usa bash, git y jq.
# Uso: bash .github/scripts/etapas_cambiadas_test.sh
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/etapas_cambiadas.sh"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cd "$dir"

git init -q
git config user.email prueba@example.com
git config user.name prueba

mkdir -p stages/0-bootstrap stages/2-security stages/4-ai-platform stages/5-sandboxes \
  modules/kms modules/kms-extra modules/cost-guard/presupuesto modules/cost-guard/funcion
echo 'module "kms" { source = "../../modules/kms" }' > stages/0-bootstrap/main.tf
echo 'module "kms" { source = "../../modules/kms" }' > stages/2-security/main.tf
echo 'module "cg" { source = "../../modules/cost-guard" }' > stages/4-ai-platform/main.tf
echo 'module "p" {
  source   = "../../modules/cost-guard/presupuesto"
}' > stages/5-sandboxes/main.tf
for f in modules/kms/main.tf modules/kms-extra/main.tf modules/cost-guard/main.tf \
  modules/cost-guard/presupuesto/main.tf modules/cost-guard/funcion/main.py; do
  echo "# v1" > "$f"
done
git add -A
git commit -qm base

fallas=0
caso() {
  local nombre="$1" esperado="$2"
  shift 2
  git checkout -q -B caso "$(git rev-list --max-parents=0 HEAD)"
  for f in "$@"; do echo "# v2" >> "$f"; done
  git commit -qam "$nombre"
  local obtenido
  obtenido=$(bash "$script" HEAD~1 HEAD)
  if [ "$obtenido" = "$esperado" ]; then
    echo "ok    $nombre: $obtenido"
  else
    echo "FALLA $nombre: esperado $esperado, obtenido $obtenido"
    fallas=$((fallas + 1))
  fi
}

caso "submódulo presupuesto" '["4-ai-platform","5-sandboxes"]' modules/cost-guard/presupuesto/main.tf
caso "raíz de cost-guard" '["4-ai-platform"]' modules/cost-guard/main.tf
caso "código de la función" '["4-ai-platform"]' modules/cost-guard/funcion/main.py
caso "kms sin 0-bootstrap" '["2-security"]' modules/kms/main.tf
caso "prefijo parecido no cuenta" '[]' modules/kms-extra/main.tf
caso "carpeta de la etapa" '["5-sandboxes"]' stages/5-sandboxes/main.tf

[ "$fallas" -eq 0 ]
