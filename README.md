# gcp-ai-sandbox

Sandbox de IA sobre Google Cloud definido con Terraform: una *landing zone* (organización, seguridad, redes) más una plataforma de Vertex AI y GKE con GPU compartida, y un sandbox por equipo que se pide con un archivo YAML. Se entregó en 5 sprints.

## Estado

Las seis etapas (`0-bootstrap` a `5-sandboxes`) y todos los módulos están implementados y probados con proveedores simulados. **Desplegado por primera vez en noviembre de 2026** en una cuenta de free trial (sin GPU y con 5 proyectos como máximo), con los ajustes que explica [`docs/despliegue.md`](docs/despliegue.md#despliegue-en-una-cuenta-de-free-trial). Cómo entrar a lo desplegado: [`docs/acceso.md`](docs/acceso.md). Diagrama interactivo de la arquitectura desplegada: [redesaura.github.io/gcp-ai-sandbox](https://redesaura.github.io/gcp-ai-sandbox/) (código en [`docs/arquitectura`](docs/arquitectura/index.html)). Los cambios a la infraestructura entran por pull request; no apliques nada a mano contra la organización fuera del procedimiento de esa guía.

Lo que sí se valida en cada pull request: `terraform fmt`, `validate` y `test` con `mock_provider`, tflint, checkov, las políticas de los archivos de equipo con OPA y Conftest, y la función de apagado por costo con pytest. Los proveedores simulados no revisan valores (roles, APIs, tipos de máquina), así que el primer despliegue real puede encontrar errores que las pruebas no ven. Los huecos conocidos están en [`decisions.md`](decisions.md).

## Estructura

```
gcp-ai-sandbox/
├── .github/
│   ├── CODEOWNERS                # plataforma es dueña de todo; cada líder, de su archivo de equipo
│   ├── dependabot.yml            # actualizaciones de las GitHub Actions fijadas por commit
│   ├── scripts/                  # etapas afectadas, costo contra presupuesto, vencimientos
│   └── workflows/
│       ├── pages.yml             # publica el diagrama de docs/arquitectura en GitHub Pages
│       ├── terraform-ci.yml      # checks estáticos, políticas y pytest en cada PR
│       ├── terraform-plan.yml    # plan con estimación de costo en cada PR (con GCP_HABILITADO)
│       ├── terraform-apply.yml   # apply en orden después del merge (con GCP_HABILITADO)
│       ├── terraform-etapa.yml   # flujo reutilizable de plan, apply y drift de una etapa
│       └── tareas-programadas.yml # drift diario, avisos de vencimiento y borrado de sandboxes
├── .tflint.hcl                   # configuración de tflint (plugin de reglas de Google 0.39.0)
├── decisions.md                  # lo que decidimos donde el reto era ambiguo
├── docs/
│   ├── adr/                      # registros de decisiones de arquitectura
│   ├── arquitectura/             # diagrama interactivo de lo desplegado, con capturas 16:9
│   ├── contratos-entre-etapas.md # entradas, salidas y orden de aplicación de cada etapa
│   ├── despliegue.md             # de una organización vacía al primer sandbox
│   ├── guia-equipos.md           # cómo pedir un sandbox y usar GPU sin gastar de más
│   ├── plan-ip.md                # rangos de red
│   └── runbooks.md               # procedimientos de operación
├── modules/
│   ├── agents/                   # agente en Cloud Run interno con herramientas aprobadas
│   ├── ai-guardrails/            # Model Armor y registro de peticiones en BigQuery
│   ├── cost-guard/               # tópico y función que apagan un sandbox al 100 % del presupuesto
│   │   └── presupuesto/          # presupuesto mensual por sandbox con avisos al 50, 80 y 100 %
│   ├── data-lake/                # zonas raw y curated con CMEK
│   ├── dlp-pipeline/             # anonimización de raw a curated con Sensitive Data Protection
│   ├── firewall/                 # política de firewall jerárquica
│   ├── gke-gpu/                  # clúster privado con node pools de GPU que escalan a cero
│   ├── hybrid-connectivity/      # HA VPN hacia on-premises
│   ├── kms/                      # key rings y llaves CMEK por región
│   ├── mlops/                    # Artifact Registry, metadata de Vertex AI y Feature Store
│   ├── network-hub/              # VPC hub, NCC, DNS privado
│   ├── network-spoke/            # VPC spoke, PSA, PSC, Cloud NAT
│   ├── observability/            # tablero de GPU, alerta de GPU ociosa, SLO y vista de costos
│   ├── project-factory/          # proyecto con APIs, agentes de servicio, Shared VPC y cuotas de GPU
│   ├── tpu/                      # TPU VM sin IP pública
│   ├── vector-search/            # índice y endpoint privado de Vector Search (hoy se crea por API)
│   ├── vertex-endpoints/         # endpoint privado por PSC con registro de peticiones
│   ├── vertex-models/            # política de modelos permitidos de Model Garden
│   ├── vertex-training/          # bucket, TensorBoard y metadata para entrenamiento
│   ├── vpc-sc/                   # access policy, access level y perímetro de VPC-SC
│   └── workbench/                # instancia de Workbench con apagado por inactividad
├── policies/                     # reglas de Rego para los archivos de equipo
└── stages/                       # cada etapa es una configuración de Terraform independiente
    ├── 0-bootstrap/              # proyecto semilla, bucket de estado, KMS, cuentas de servicio, WIF
    ├── 1-org/                    # carpetas, proyectos de common, políticas de organización, logging, SCC
    ├── 2-security/               # CMEK, Secret Manager, VPC-SC, firewall jerárquico
    ├── 3-networks/               # Shared VPC hub-and-spoke y HA VPN
    ├── 4-ai-platform/            # Vertex AI, lago de datos, GKE con GPU, cost-guard, observabilidad
    └── 5-sandboxes/              # un sandbox por archivo de teams/
```

Cada etapa y cada módulo tiene su `versions.tf` (Terraform `>= 1.9.0, < 2.0.0`, proveedores `google` y `google-beta` `~> 6.0`), su `.terraform.lock.hcl` versionado (6.50.0) y sus pruebas en `tests/`. Las etapas se pasan valores por variables, nunca leyendo el estado de otra; qué recibe y qué entrega cada una está en [`docs/contratos-entre-etapas.md`](docs/contratos-entre-etapas.md).

Los recursos usan el prefijo `redesaura` (por ejemplo `redesaura-seed` y `redesaura-tfstate`). Va en minúsculas porque Google Cloud no acepta mayúsculas en IDs de proyecto ni nombres de bucket.

## Requisitos

- Terraform 1.9 (el CI usa 1.9.8):
  ```bash
  brew tap hashicorp/tap
  brew install hashicorp/tap/terraform
  ```
- Opcionales, para correr en local lo mismo que el CI: tflint, checkov, OPA 0.70, Conftest 0.56 y Python 3.12.

## Comandos

Formato de todo el repo, desde la raíz:

```bash
terraform fmt -check -recursive   # solo revisa
terraform fmt -recursive          # corrige el formato
```

Validar y probar una etapa o un módulo (cualquier directorio de la matriz del CI):

```bash
cd stages/4-ai-platform           # o modules/gke-gpu, modules/cost-guard/presupuesto...
terraform init -backend=false     # descarga los proveedores, sin estado remoto
terraform validate
terraform test
tflint --init --config "$(git rev-parse --show-toplevel)/.tflint.hcl"
tflint --config "$(git rev-parse --show-toplevel)/.tflint.hcl"
```

Checkov sobre todo el repo:

```bash
checkov -d . --framework terraform --quiet --compact
```

Políticas de los archivos de equipo:

```bash
opa check --strict policies/
opa test policies/ -v
conftest test --combine --policy policies --data policies/data.yaml stages/5-sandboxes/teams/*.yaml
```

Pruebas de la función de `cost-guard`:

```bash
cd modules/cost-guard/funcion
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt pytest==8.3.4
.venv/bin/python -m pytest -q
```

Si cambias la versión de un proveedor, regenera el lock file para Mac y Linux (el CI corre en Linux):

```bash
terraform providers lock -platform=darwin_arm64 -platform=darwin_amd64 -platform=linux_amd64
```

## Integración continua

`terraform-ci.yml` corre en cada pull request a `main`, sin credenciales de Google:

1. `checks (<directorio>)`, uno por cada etapa y módulo: `fmt -check`, `init -backend=false`, `validate`, `test` y tflint.
2. `funcion-cost-guard`: pytest de la función de apagado.
3. `checkov`: todo el repositorio, una vez; los hallazgos que no aplican se justifican en el recurso con `#checkov:skip=<ID>:<razón>`.
4. `policies`: `opa check`, `opa test` y Conftest sobre los archivos de `stages/5-sandboxes/teams/`. La fecha futura solo se exige a los archivos que cambian en el PR.

Plan con Infracost, apply después del merge, drift diario y borrado de sandboxes vencidos ya están escritos, pero solo corren con la variable del repositorio `GCP_HABILITADO = true`. Los avisos de vencimiento corren siempre. Cómo conectar el pipeline a GCP está en [`docs/despliegue.md`](docs/despliegue.md#github).

## Cómo contribuir

`main` tiene un ruleset que exige pull request, no deja hacer force push ni borrar la rama, y pide que pase el check `checks (stages/0-bootstrap)`. Hoy no exige aprobaciones ni la revisión de los code owners. Antes de encender el pipeline hay que ampliarlo (code owners, dos aprobaciones de plataforma para la base, todos los checks de `terraform-ci`) y crear los environments; la lista está en [`docs/despliegue.md`](docs/despliegue.md#protección-de-main).

```bash
git switch main && git pull
git switch -c mi-rama
# ...cambios...
terraform fmt -recursive
git add <archivos> && git commit -m "feat(modulo): descripción"
git push -u origin mi-rama
```

Después abre el pull request en GitHub y espera a que los checks estén en verde. Los mensajes de commit siguen Conventional Commits en inglés; el código, las variables y la documentación van en español.

## Documentación

- [Arquitectura desplegada](https://redesaura.github.io/gcp-ai-sandbox/): diagrama interactivo con recorridos y criterios de aceptación; capturas en [`docs/arquitectura`](docs/arquitectura/).
- [Despliegue](docs/despliegue.md): de una organización vacía al primer sandbox.
- [Guía para equipos](docs/guia-equipos.md): cómo pedir un sandbox y usar GPU sin gastar de más.
- [Runbooks](docs/runbooks.md): presupuesto al 100 %, drift, vencimientos, modelos, VPN, VPC-SC, DLP, cuotas y alta de equipos.
- [Contratos entre etapas](docs/contratos-entre-etapas.md) y [plan de IP](docs/plan-ip.md).
- [Decisiones](decisions.md) y [ADRs](docs/adr/).
- Etapas: [1-org](stages/1-org/README.md), [2-security](stages/2-security/README.md), [3-networks](stages/3-networks/README.md), [4-ai-platform](stages/4-ai-platform/README.md), [5-sandboxes](stages/5-sandboxes/README.md) y [archivos de equipo](stages/5-sandboxes/teams/README.md). `0-bootstrap` todavía no tiene README; lo que crea está en [el despliegue](docs/despliegue.md#0-bootstrap).
- [Políticas](policies/README.md) de los archivos de equipo.

## Código de terceros

`1-org` adapta partes de [terraform-example-foundation](https://github.com/terraform-google-modules/terraform-example-foundation) (Google LLC, licencia Apache-2.0), versión `v7.0.0`. Los archivos adaptados conservan el encabezado de licencia original y la nota "Modificado por redesAura"; el texto completo de la licencia está en [`stages/1-org/LICENSE-terraform-example-foundation.txt`](stages/1-org/LICENSE-terraform-example-foundation.txt).

Las demás etapas y módulos son código propio.

El diagrama de [`docs/arquitectura`](docs/arquitectura/) usa los [íconos oficiales de Google Cloud](https://cloud.google.com/icons) y las marcas de GitHub y Terraform de [Simple Icons](https://simpleicons.org/) (CC0); cada marca pertenece a su dueño.
