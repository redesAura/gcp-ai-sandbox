#!/usr/bin/env bash
# Imprime, en orden de aplicación, las etapas (sin 0-bootstrap) afectadas entre dos commits
# como lista JSON. Una etapa cambia si cambia su carpeta o algo bajo la ruta de un módulo que usa
# (la ruta completa del source, por ejemplo modules/cost-guard/presupuesto).
# Uso: etapas_cambiadas.sh <commit_base> <commit_head>
set -euo pipefail

base="$1"
head="$2"

etapas=$(find stages -mindepth 1 -maxdepth 1 -type d -name '[1-9]-*' -exec basename {} \; | sort)

if [[ "$base" =~ ^0+$ ]] || ! git cat-file -e "$base^{commit}" 2>/dev/null; then
  cambios=$(printf '%s\n' $etapas | sed 's|^|stages/|; s|$|/|')
else
  cambios=$(git diff --name-only "$base"..."$head")
fi

# Rutas de módulos que usa una etapa, como modules/cost-guard/presupuesto (sin la barra final)
modulos_de() {
  grep -rhos --include='*.tf' 'source *= *"\(\.\./\)*modules/[^"]*"' "stages/$1" \
    | sed 's|.*"\(\.\./\)*\(modules/[^"]*\)"|\2|; s|/*$||' | sort -u
}

seleccion=()
for etapa in $etapas; do
  if printf '%s\n' "$cambios" | grep -q "^stages/$etapa/"; then
    seleccion+=("$etapa")
    continue
  fi
  for m in $(modulos_de "$etapa"); do
    # Prefijo exacto: modules/cost-guard/ cubre también modules/cost-guard/presupuesto/
    if printf '%s\n' "$cambios" | awk -v p="$m/" 'index($0, p) == 1 { e = 1 } END { exit !e }'; then
      seleccion+=("$etapa")
      break
    fi
  done
done

if [ ${#seleccion[@]} -eq 0 ]; then
  echo '[]'
else
  printf '%s\n' "${seleccion[@]}" | jq -R . | jq -cs .
fi
