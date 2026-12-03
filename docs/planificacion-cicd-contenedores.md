# Planificación, CI/CD y contenedores

Este documento responde a las secciones **1, 2 y 3** de la letra del obligatorio:

1. Planificación y seguimiento
2. Integración y entrega continua (CI/CD)
3. Containerización y despliegue

Para cada requisito dice **cómo lo resolvimos**, **dónde está implementado** (archivo o workflow) y **cuál es la evidencia**. No repite el README: el README explica cómo usar el proyecto; este documento justifica que se cumple cada punto.

> Los enlaces a archivos son relativos a la raíz del repositorio. Las capturas están en `docs/evidencia/` y `docs/tablero/`.

## Resumen

| # | Requisito de la letra | Dónde está | Evidencia | Estado |
|---|---|---|---|---|
| 1.1 | Kanban o Scrum | GitHub Projects "DevOps-Tablero-Kanban", `scripts/tablero.sh` | Capturas en `docs/tablero/` | ✅ |
| 1.2 | Capturas del tablero en 3 momentos | `docs/tablero/` | Ver [1.2](#12-evolución-del-tablero) | ⚠️ Falta la captura del cierre |
| 1.3 | El tablero refleja todas las tareas (infra, seguridad, testing, observabilidad) | Etiquetas por área en `scripts/tablero.sh` | Ver [1.3](#13-el-tablero-refleja-todas-las-tareas) | ✅ |
| 2.1 | Pipelines para Dev, Test y Prod | `.github/workflows/cd.yml`, `.github/workflows/deploy.yml` | Corrida #13 del CD (30/11): Dev → Test → Prod en verde | ✅ |
| 2.2 | Etapas: build, tests, calidad, seguridad, imagen, despliegue | `ci.yml` + `cd.yml` + `deploy.yml` | Ver [2.2](#22-etapas-de-cada-pipeline) | ✅ |
| 2.3 | Quality gates entre ambientes | `needs:` entre jobs, Trivy, Newman, verificación de versión, aprobación manual de prod, ruleset de `main` | PR bloqueado por Trivy y por Newman | ✅ |
| 2.4 | Pipeline reproducible y como código | YAML versionado, acciones fijadas por SHA, herramientas con versión fija | Los tres workflows en `.github/workflows/` | ✅ |
| 3.1 | Imágenes optimizadas (mínimas, multi-stage, no-root, `.dockerignore`) | `src/<servicio>/Dockerfile` y `.dockerignore` | Mediciones antes/después | ✅ |
| 3.2 | Container registry | ECR, `infra/modules/ecr`, `infra/shared` | `docs/infra/ecr.md`, mail del escaneo de ECR | ✅ |
| 3.3 | Orquestación en la nube | ECS Fargate, `infra/ecs.tf`, `infra/services.tf`, `infra/modules/ecs-service` | URLs de los 3 ambientes | ⚠️ Faltan capturas de ECS |

Lo que falta está juntado al final, en [Pendientes](#pendientes).

---

## 1. Planificación y seguimiento

### 1.1 Metodología: Kanban

Elegimos **Kanban** y no Scrum por cómo trabaja el equipo:

- Somos tres personas con horarios distintos y trabajo en paralelo (infra, pipelines, seguridad). No hay un momento fijo para hacer *sprint planning* o *daily*.
- El trabajo es un **flujo continuo** de tareas que tienen dependencias entre sí (por ejemplo, el CD no se puede hacer sin ECR y sin ECS). En Kanban una tarea arranca cuando se libera la anterior, sin esperar al próximo sprint.
- Cada tarea termina en un PR. El tablero muestra en qué estado está cada una y quién la tiene.

**Herramienta:** GitHub Projects, en el mismo repositorio que el código. Cada tarjeta es un **issue** de GitHub, y cada PR lo cierra con `Closes #N`. Así el tablero se mueve solo cuando se mergea el PR, y desde cada tarjeta se llega al PR y al código que la resolvió.

**Columnas:**

| Columna | Significado |
|---|---|
| Backlog | Tarea identificada, todavía sin priorizar |
| Todo | Priorizada, lista para empezar |
| In Progress | Alguien la está haciendo (tiene responsable asignado) |
| In Review | Hay un PR abierto esperando revisión |
| Done | PR mergeado a `main` |

**Cómo se creó:** el tablero, las etiquetas y los issues iniciales se crean con el script [`scripts/tablero.sh`](../scripts/tablero.sh) (PR #28). Es idempotente: se puede volver a correr sin duplicar issues ni mover tarjetas que ya avanzaron. Así el tablero también es "como código".

### 1.2 Evolución del tablero

La letra pide capturas del tablero en al menos tres momentos: inicio, mitad y cierre. Tenemos cuatro: además del cierre, una del día anterior a cerrar las últimas tareas.

**1. Inicio:** el tablero recién creado con `scripts/tablero.sh`, con las tareas planificadas para todo el proyecto.

![Tablero al inicio del proyecto](tablero/01_tablero_inicio.png)

**2. Mitad:** parte de las tareas ya en Done y otras en curso.

![Tablero a la mitad del proyecto](tablero/02_tablero_mitad.png)

**3. Antes del cierre (02/12/2026):** 27 tareas en Done. Quedan abiertas las capturas del tablero (#4), logs y dashboard (#24), tfvars y outputs (#22) y el ensayo de la defensa (#27).

![Tablero antes del cierre](tablero/03_tablero_pre-cierre.png)

**4. Cierre:** ⚠️ **PENDIENTE** `docs/tablero/04_tablero_cierre.png`, cuando no queden tareas abiertas.

<!-- Cuando esté la captura, reemplazar la línea de arriba por:
**4. Cierre (<fecha>):** todas las tareas en Done.

![Tablero al cierre del proyecto](tablero/04_tablero_cierre.png)
-->

**Línea de tiempo del trabajo (según los merges a `main`):**

| Período | Qué se terminó | PRs |
|---|---|---|
| 01/11 – 03/11 | Tablero, CONTRIBUTING, sacar credenciales del código | #28, #29, #30 |
| 05/11 – 07/11 | Dockerfiles multi-stage y no-root de los 6 servicios. CI de build en PRs, Gitleaks, Semgrep | #31, #33, #34, #35, #37, #38 |
| 09/11 – 11/11 | Arreglo de vulnerabilidades, Trivy (SCA e imágenes), SonarCloud | #39 – #46 |
| 14/11 – 20/11 | Backend de Terraform, red, ECR, publicación en ECR, Newman en el CI, security groups, RDS/Redis/secretos | #47 – #55 |
| 21/11 – 25/11 | ECS + ALB, los 6 servicios en ECS, CD Dev → Test → Prod | #56 – #62 |
| 27/11 – 02/12 | Lambda de notificaciones, observabilidad, informes de calidad y seguridad | #63 – #70 |

### 1.3 El tablero refleja todas las tareas

Cada issue tiene una **etiqueta de área** (definidas en `scripts/tablero.sh`). La letra pide explícitamente infraestructura, seguridad, testing y observabilidad: todas tienen su etiqueta y sus tareas.

| Etiqueta | Área | Ejemplos de tareas del tablero |
|---|---|---|
| `infra` | Terraform y AWS | Backend S3, módulo de red, ECS + ECR + ALB, DB/Redis/secretos, tfvars por ambiente, Lambda de notificaciones |
| `seguridad` | DevSecOps | Gitleaks, SCA y escaneo de imágenes con Trivy, SAST con Semgrep, sacar secretos del código |
| `testing` | Pruebas y calidad | Tests de integración con Newman, análisis estático y quality gate (SonarCloud) |
| `observabilidad` | Monitoreo | Logs, métricas y dashboard; alertas y runbooks |
| `ci-cd` | Pipelines | CI en PRs, publicación en ECR, CD Dev → Test → Prod |
| `docker` | Contenedores | Dockerfiles optimizados (Go, Node, Python), quitar puertos de DB/Redis |
| `docs` | Documentación y gestión | Tablero, CONTRIBUTING, capturas, informes, README, ADRs, ensayo de la defensa |

Además de las tareas creadas al principio, se agregaron al tablero las que fueron apareciendo (por ejemplo, el módulo de security groups #48 o el despliegue de los 6 servicios #57), para que el tablero muestre todo el trabajo real y no solo el plan inicial.

---

## 2. Integración y entrega continua (CI/CD)

El proceso tiene **dos pipelines**, los dos escritos en YAML dentro de `.github/workflows/`:

| Pipeline | Archivo | Cuándo corre | Qué hace |
|---|---|---|---|
| **CI** | [`ci.yml`](../.github/workflows/ci.yml) | En cada PR hacia `main` (y en cada push a `main`) | Construye, prueba y analiza el código. **Si algo falla, no se puede mergear** |
| **CD** | [`cd.yml`](../.github/workflows/cd.yml) + [`deploy.yml`](../.github/workflows/deploy.yml) | En cada merge a `main` | Publica la imagen en ECR y la despliega en Dev → Test → Prod |

```mermaid
flowchart LR
    subgraph CI["CI · en cada PR (ci.yml)"]
        direction TB
        B["Build de las 6 imágenes"] --> S["Trivy sobre cada imagen"]
        G["Gitleaks<br/>(secretos)"]
        SG["Semgrep<br/>(SAST)"]
        TF["Trivy fs<br/>(SCA dependencias)"]
        SC["SonarCloud<br/>(quality gate)"]
        N["Newman<br/>(integración)"]
    end

    CI -->|"17 checks en verde<br/>+ 1 aprobación"| M["Merge a main"]

    subgraph CD["CD · en cada merge (cd.yml + deploy.yml)"]
        direction TB
        V["Versión = SHA corto"] --> P["Build + Trivy + push a ECR"]
        P --> D["Dev: apply + Newman"]
        D -->|"pasa"| T["Test: apply + Newman"]
        T -->|"pasa"| A{"Aprobación<br/>manual"}
        A -->|"aprobado"| PR["Prod: apply + humo"]
    end

    M --> CD

    classDef sec fill:#fdecec,stroke:#d64545,color:#111
    classDef gate fill:#fff8db,stroke:#c99a00,color:#111
    class S,G,SG,TF,SC sec
    class A gate
```

En rojo: las etapas de calidad y seguridad. En amarillo: la aprobación humana antes de producción.

### 2.1 Tres ambientes: Dev, Test y Prod

Cada ambiente es una copia completa de Tero en AWS (red, ALB, cluster ECS con los 6 servicios, RDS y Redis), creada con el mismo código Terraform y distinta configuración:

| Ambiente | Workspace de Terraform | Variables | GitHub Environment | Cómo se despliega |
|---|---|---|---|---|
| Dev | `dev` | [`infra/envs/dev.tfvars`](../infra/envs/dev.tfvars) | `dev` | Automático en cada merge |
| Test | `test` | [`infra/envs/test.tfvars`](../infra/envs/test.tfvars) | `test` | Automático si Dev pasó |
| Prod | `prod` | [`infra/envs/prod.tfvars`](../infra/envs/prod.tfvars) | `prod` (con *required reviewers*) | Si Test pasó **y** alguien del equipo lo aprueba |

El CD llama **tres veces** al mismo workflow reutilizable `deploy.yml`, una por ambiente. Los pasos del despliegue están escritos una sola vez, así que los tres ambientes se despliegan exactamente igual; solo cambia el nombre del ambiente y el tipo de prueba.

**Evidencia:** la corrida **#13 del CD** (30/11/2026, commit `cde385f`, PR #66) desplegó la misma versión en Dev, Test y Prod, todo en verde. Las URLs de los tres ambientes quedaron registradas en [`docs/evidencia/cd/20261130_3_ambientes_antes.png`](evidencia/cd/20261130_3_ambientes_antes.png).

![URLs de los tres ambientes (salida de terraform output)](evidencia/cd/20261130_3_ambientes_antes.png)

⚠️ **PENDIENTE:** captura de la corrida #13 del CD en GitHub Actions (Dev → Test → Prod en verde). No necesita AWS, solo abrir la corrida. Nombre sugerido: `docs/evidencia/cd/2026-11-30_actions_cd-3-ambientes-verde.png`.

### 2.2 Etapas de cada pipeline

La letra pide seis etapas como mínimo. Esta tabla dice en qué job está cada una:

| Etapa (letra) | CI del PR (`ci.yml`) | CD (`cd.yml` / `deploy.yml`) |
|---|---|---|
| **Build / compilación** | Job `build`: construye las 6 imágenes (matriz `ui, catalog, cart, orders, checkout, admin`). La compilación de cada lenguaje ocurre dentro del Dockerfile multi-stage | Job `publish`: vuelve a construir cada imagen, esta vez para publicarla |
| **Pruebas automatizadas** | Job `integration`: levanta la app con `docker compose` y corre la colección de Postman con **Newman** (catálogo → carrito → checkout → orden) | `deploy.yml`: la **misma colección** de Newman contra el ALB de Dev y de Test. En Prod, prueba de humo de solo lectura |
| **Calidad de código** | Job `sonarcloud`: **SonarCloud** con `sonar.qualitygate.wait=true` (si el quality gate falla, el job falla). Umbrales en el comentario del job y en [`docs/calidad/informe-calidad.md`](calidad/informe-calidad.md) | Ya se exigió en el PR (ver [2.3](#23-quality-gates-entre-ambientes)) |
| **Seguridad** | `gitleaks` (secretos), `semgrep` (SAST), `trivy-fs` (SCA de dependencias), `scan` (Trivy sobre cada imagen). Detalle en [`docs/seguridad/informe-seguridad.md`](seguridad/informe-seguridad.md) | `publish`: Trivy sobre la imagen final **antes** de subirla. Además, ECR escanea cada imagen al recibirla |
| **Publicación de imagen** | No publica (`push: false`): en un PR solo se construye | `publish`: sube `tero/<servicio>:<sha>` a **ECR** solo si Trivy pasó |
| **Despliegue** | No despliega | `deploy-dev`, `deploy-test`, `deploy-prod`: `terraform apply` con `image_tag=<sha>`, espera a que los 6 servicios estén estables y verifica que corran esa versión |

Los 17 checks del CI son: 6 builds + 6 escaneos de imagen + Gitleaks + Semgrep + Trivy fs + SonarCloud + Newman. Todos son **obligatorios** en el ruleset de `main`.

### 2.3 Quality gates entre ambientes

Un *quality gate* es un control que, si falla, **frena** el avance. Ningún artefacto pasa al siguiente paso si no cumple los umbrales:

| # | Gate | Dónde está | Umbral | Si falla |
|---|---|---|---|---|
| 1 | Los 17 checks del CI | Ruleset de `main` (checks obligatorios + rama al día) | Todos en verde | No se puede mergear el PR |
| 2 | Revisión humana del código | Ruleset de `main` | 1 aprobación de alguien distinto al último que hizo push | No se puede mergear |
| 3 | SonarCloud | Job `sonarcloud` | Quality gate "Sonar way" sobre código nuevo: rating A en confiabilidad, seguridad y mantenibilidad, duplicación ≤ 3 %, hotspots revisados | El PR queda en rojo |
| 4 | Trivy (imágenes y dependencias) | Jobs `scan`, `trivy-fs` y `publish` | 0 vulnerabilidades **HIGH o CRITICAL con arreglo disponible** (`--severity HIGH,CRITICAL --ignore-unfixed --exit-code 1`) | El PR queda en rojo / la imagen **no se publica** en ECR |
| 5 | Gitleaks y Semgrep | Jobs `gitleaks` y `semgrep` | 0 secretos / 0 hallazgos de severidad ERROR | El PR queda en rojo |
| 6 | Dev sano | `deploy-test` tiene `needs: deploy-dev` | Deploy estable + los 6 servicios con la versión nueva + Newman en verde | **No se despliega en Test** |
| 7 | Test sano | `deploy-prod` tiene `needs: deploy-test` | Igual que Dev | **No se despliega en Prod** |
| 8 | Aprobación de producción | GitHub Environment `prod` con *required reviewers* | Un integrante aprueba en *Review deployments* | El job de Prod queda en pausa |

Dos detalles importantes:

- **"Build once, promote many":** la imagen se construye **una sola vez** y los tres ambientes despliegan la misma, con el mismo tag (el SHA del commit). Lo que llega a Prod es exactamente lo que pasó las pruebas en Dev y Test. ECR tiene **tags inmutables**: una versión publicada no se puede pisar.
- **Rollback detectado:** si una versión nueva no arranca, el *circuit breaker* de ECS vuelve solo a la anterior y el servicio queda "estable". Por eso `deploy.yml` no se conforma con "estable": verifica que los 6 servicios corran **exactamente** el tag nuevo. Si no, falla y la promoción se corta.

**Evidencia de que los gates frenan:**

| Qué muestra | Archivo |
|---|---|
| Trivy encuentra vulnerabilidades y el job falla | [`docs/evidencia/seguridad/2026-12-01_trivy_gate-falla.png`](evidencia/seguridad/2026-12-01_trivy_gate-falla.png) |
| El PR queda bloqueado por Trivy | [`docs/evidencia/seguridad/2026-12-01_github_pr-bloqueado-trivy.png`](evidencia/seguridad/2026-12-01_github_pr-bloqueado-trivy.png) |
| Newman falla | [`docs/evidencia/testing/2026-12-01_newman_gate-falla.png`](evidencia/testing/2026-12-01_newman_gate-falla.png) |
| El PR queda bloqueado por Newman | [`docs/evidencia/testing/2026-12-01_github_pr-bloqueado-newman.png`](evidencia/testing/2026-12-01_github_pr-bloqueado-newman.png) |
| Reglas de `main` (checks obligatorios, aprobación) | [`docs/evidencia/git/2026-12-01_github_reglas-main.png`](evidencia/git/2026-12-01_github_reglas-main.png) |
| Push directo a `main` rechazado | [`docs/evidencia/git/2026-12-01_terminal_push-directo-main-rechazado.png`](evidencia/git/2026-12-01_terminal_push-directo-main-rechazado.png) |
| Gitleaks detecta un secreto | [`docs/evidencia/seguridad/2026-11-07_gitleaks_secreto-detectado.png`](evidencia/seguridad/2026-11-07_gitleaks_secreto-detectado.png) |
| Panel de SonarCloud | [`docs/evidencia/calidad/2026-12-01_sonarcloud_panel.png`](evidencia/calidad/2026-12-01_sonarcloud_panel.png) |
| Newman en verde en el CI | [`docs/evidencia/testing/2026-11-15_newman_ci-verde.png`](evidencia/testing/2026-11-15_newman_ci-verde.png) |

![PR bloqueado por Trivy](evidencia/seguridad/2026-12-01_github_pr-bloqueado-trivy.png)

![PR bloqueado por Newman](evidencia/testing/2026-12-01_github_pr-bloqueado-newman.png)

⚠️ **PENDIENTE (recomendado):** captura de la pantalla *Review deployments* de una corrida del CD esperando la aprobación de `prod`. La configuración de *required reviewers* vive en GitHub (Settings → Environments), no en el código, así que la captura es la única prueba de que existe.

### 2.4 Pipeline reproducible y definido como código

Todo el proceso está en tres archivos YAML versionados en Git. No hay pasos manuales escondidos en la interfaz de GitHub, salvo la configuración de los Environments y del ruleset (que se documenta con capturas).

Qué hace que una corrida sea **repetible** (el mismo commit da el mismo resultado):

| Práctica | Dónde | Por qué |
|---|---|---|
| Acciones de GitHub fijadas por **SHA de commit** (no `@v4`) | Todos los `uses:` de los workflows | Un tag se puede mover; un SHA no. Evita que una acción cambie sin aviso (ataque de *supply chain*) |
| Herramientas con **versión fija** | `aquasec/trivy:0.57.0`, `zricethezav/gitleaks:v8.21.2`, `semgrep/semgrep:1.95.0`, `postman/newman:6.1.3-alpine`, Terraform `1.14.9` | Una versión nueva de la herramienta podría cambiar el resultado |
| Dependencias **bloqueadas** | `npm ci` con `package-lock.json`, `yarn install --immutable` con `yarn.lock`, `go.sum`, `requirements.txt` | El build instala exactamente las mismas versiones cada vez |
| Workflow reutilizable | `deploy.yml` llamado 3 veces | Los tres ambientes se despliegan con los mismos pasos |
| Infraestructura como código | `terraform plan -out=tfplan` + `terraform apply tfplan` | Se aplica exactamente el plan que quedó en el log |
| Tag de la imagen = SHA del commit | Job `version` de `cd.yml` | Cada imagen se puede rastrear hasta el commit que la generó |
| Mínimo privilegio | `permissions: contents: read`; `deploy.yml` recibe solo las 3 credenciales de AWS | Si un paso se comprometiera, tiene el menor acceso posible |

Más detalle de la operación del CD (cómo aprobar prod, re-ejecutar o hacer rollback) en [`docs/infra/cd.md`](infra/cd.md).

---

## 3. Containerización y despliegue

### 3.1 Imágenes optimizadas

Los 6 microservicios tienen su `Dockerfile` y su `.dockerignore` en `src/<servicio>/`.

| Servicio | Lenguaje | Etapa de build | Imagen final | Usuario |
|---|---|---|---|---|
| catalog | Go | `golang:1.27-alpine` | `gcr.io/distroless/static-debian12:nonroot` | `nonroot` |
| orders | Go | `golang:1.27-alpine` | `gcr.io/distroless/static-debian12:nonroot` | `nonroot` |
| ui | Node (TypeScript) | `node:22-bookworm-slim` | `gcr.io/distroless/nodejs22-debian13:nonroot` | `nonroot` |
| admin | Node (TypeScript) | `node:22-bookworm-slim` | `gcr.io/distroless/nodejs22-debian13:nonroot` | `nonroot` |
| checkout | Node (NestJS) | `node:22-bookworm-slim` | `gcr.io/distroless/nodejs22-debian13:nonroot` | `nonroot` |
| carts | Python (FastAPI) | `python:3.12-slim` | `python:3.12-slim` (+ parches con `apt-get upgrade`) | `appuser` |

Cómo se cumple cada buena práctica que nombra la letra:

**Imágenes base mínimas (distroless).** Cinco de los seis servicios terminan en una imagen **distroless**: no tiene shell, ni gestor de paquetes, ni utilidades. Solo lo necesario para correr el programa. Menos cosas adentro significa menos tamaño y menos vulnerabilidades posibles. En Go, el binario se compila estático (`CGO_ENABLED=0`) y la imagen final pesa unos 2 MB más el binario.

**Multi-stage.** Todos los Dockerfiles tienen dos etapas: una para **compilar** (con el compilador, el código fuente y las dependencias de desarrollo) y otra para **ejecutar**, que recibe solo el resultado con `COPY --from=build`. Las herramientas de compilación nunca llegan a la imagen que se despliega. En Node, además, se borran las dependencias de desarrollo (`npm prune --omit=dev` / `yarn workspaces focus --production`) antes de copiar.

**Usuario no-root.** Todos los contenedores declaran `USER`. Si alguien explotara una vulnerabilidad de la app, no tendría permisos de administrador dentro del contenedor. Los archivos se copian con `--chown=nonroot:nonroot`.

**`.dockerignore`.** Cada servicio excluye del contexto de build lo que no hace falta o no debe entrar: `.git`, `.env` (secretos locales), `node_modules`, `dist`, cachés de Python, binarios compilados en la máquina del desarrollador. Así la imagen no puede llevarse un `.env` por accidente y el build es más rápido.

**Caché de capas.** Primero se copian los archivos de dependencias (`go.mod`/`go.sum`, `package.json`/lock, `requirements.txt`), se instalan, y recién después se copia el código. Si solo cambia el código, Docker reutiliza la capa de dependencias.

**Por qué carts no es distroless.** La imagen distroless de Python trae la versión de Python que viene con Debian (3.11 en Debian 12, 3.13 en Debian 13), y carts y sus dependencias usan Python 3.12. Para no mezclar versiones se mantuvo `python:3.12-slim` (la variante reducida de la imagen oficial) con usuario propio sin privilegios y `apt-get upgrade` para aplicar los parches de seguridad de Debian. Es una mejora posible a futuro.

**Resultados (antes → después):**

| Servicio | Tamaño de imagen | Usuario | Fuente |
|---|---|---|---|
| catalog | 570 MB → **18,6 MB** (−97 %) | root → nonroot | [`docs/contenedores/docker-go.md`](contenedores/docker-go.md) (PR #31) |
| orders | 499 MB → **15,4 MB** (−97 %) | root → nonroot | [`docs/contenedores/docker-go.md`](contenedores/docker-go.md) (PR #31) |
| ui | 426 MB → **53,9 MB** (−87 %) | root → nonroot | PR #34 |
| admin | 426 MB → **53,5 MB** (−87 %) | root → nonroot | PR #34 |
| checkout | 465 MB → **63,6 MB** (−86 %) | root → nonroot | PR #34 |
| carts | sin medición previa → 264,6 MB en disco | root → appuser | PR #33, [`informe-seguridad.md`](seguridad/informe-seguridad.md) |

"Tamaño de imagen" es el tamaño comprimido, el que se descarga al desplegar. La medición del 01/12/2026 con uso en disco de las 6 imágenes está en [`docs/evidencia/corridas/2026-12-01/04_tamano-imagenes.txt`](evidencia/corridas/2026-12-01/04_tamano-imagenes.txt). En esa misma corrida, Trivy da **0 vulnerabilidades HIGH/CRITICAL con arreglo** en las 6 imágenes (archivos `05_trivy-image_*.txt`).

Cómo verificar el usuario (las imágenes distroless no tienen `whoami`):

```bash
docker inspect --format '{{.Config.User}}' devops-tero-2026-catalog   # nonroot:nonroot
```

### 3.2 Registro de imágenes: Amazon ECR

Las imágenes se publican en **Amazon ECR**, el registro privado de AWS. Hay un repositorio por servicio (`tero/ui`, `tero/catalog`, `tero/carts`, `tero/orders`, `tero/checkout`, `tero/admin`).

| Qué | Dónde |
|---|---|
| Repositorios (Terraform) | [`infra/modules/ecr`](../infra/modules/ecr), usado desde [`infra/shared/`](../infra/shared) |
| Publicación | Job `publish` de [`cd.yml`](../.github/workflows/cd.yml) |
| Documentación | [`docs/infra/ecr.md`](infra/ecr.md) |

| Configuración | Por qué |
|---|---|
| **Tags inmutables** | `catalog:a1b2c3d` no se puede sobrescribir: Dev, Test y Prod corren exactamente la misma imagen |
| Tag = SHA corto del commit | Se sabe qué código hay en cada imagen y en cada ambiente |
| **Escaneo al publicar** | AWS escanea cada imagen al subirla, como segunda capa además de Trivy. Si encuentra algo CRITICAL o HIGH, EventBridge avisa por mail a través de la Lambda de notificaciones |
| Cifrado AES256 | Imágenes cifradas en reposo |
| Política de limpieza (últimas 10) | No acumula imágenes viejas pero permite volver a versiones anteriores |
| Un solo ECR para los 3 ambientes (`infra/shared/`) | Es lo que permite *build once, promote many* |

**Evidencia:** mail recibido por un hallazgo del escaneo de ECR: [`docs/evidencia/infra/2026-11-27_lambda_mail-ecr.png`](evidencia/infra/2026-11-27_lambda_mail-ecr.png).

⚠️ **PENDIENTE (recomendado):** captura de la consola de ECR con los 6 repositorios y las imágenes etiquetadas con el SHA. Necesita AWS.

### 3.3 Orquestación en la nube: Amazon ECS Fargate

Los contenedores corren en **Amazon ECS con Fargate**: no hay servidores que administrar; se indica cuánta CPU y memoria necesita cada contenedor y AWS lo ejecuta.

| Pieza | Qué es | Dónde |
|---|---|---|
| Cluster | Uno por ambiente (`tero-dev-cluster`, `tero-test-cluster`, `tero-prod-cluster`), con Container Insights | [`infra/ecs.tf`](../infra/ecs.tf) |
| Módulo `ecs-service` | El molde de un microservicio: grupo de logs, task definition y servicio | [`infra/modules/ecs-service`](../infra/modules/ecs-service) |
| Los 6 servicios | Cada uno usa el módulo con su imagen, variables y secretos | [`infra/services.tf`](../infra/services.tf) |
| ALB público | Única entrada desde internet: `/admin*` → admin, el resto → ui | [`infra/modules/alb`](../infra/modules/alb) |
| ALB interno | Comunicación entre servicios (catalog, carts, checkout y orders no son accesibles desde internet) | [`infra/modules/internal-alb`](../infra/modules/internal-alb) |

Cómo se aprovecha el orquestador:

| Capacidad | Configuración | Para qué |
|---|---|---|
| Despliegue sin cortes | `deployment_minimum_healthy_percent = 100`, `deployment_maximum_percent = 200` | La versión nueva arranca al lado de la vieja; la vieja se apaga recién cuando la nueva está sana |
| Rollback automático | `deployment_circuit_breaker { enable = true, rollback = true }` | Si la versión nueva no arranca, ECS vuelve sola a la anterior |
| Health checks | El ALB consulta `GET /health` cada 15 s (2 OK → recibe tráfico, 3 fallos → se reemplaza) | Detectar y reemplazar contenedores caídos sin intervención humana |
| Secretos | La contraseña de la base se inyecta desde **Secrets Manager** al arrancar | La contraseña no está ni en la imagen, ni en el repo, ni en la task definition |
| Logs | Driver `awslogs`, un grupo por servicio en CloudWatch | Logs centralizados |

Diagramas de la arquitectura, del despliegue gradual y de los tres ambientes: [`docs/infra/despliegue-ecs.md`](infra/despliegue-ecs.md).

**Por qué ECS Fargate y no EKS:** para 6 servicios, ECS es más simple (no hay que administrar Kubernetes ni nodos), se integra directo con ALB, ECR, Secrets Manager y CloudWatch, y funciona dentro de las restricciones del Learner Lab. EKS daría más flexibilidad, pero con un costo de operación que este proyecto no necesita.

**Evidencia:**

- Corrida #13 del CD: los 6 servicios desplegados y verificados en Dev, Test y Prod (`aws ecs wait services-stable` + verificación de versión + Newman).
- URLs de los tres ambientes: [`docs/evidencia/cd/20261130_3_ambientes_antes.png`](evidencia/cd/20261130_3_ambientes_antes.png).

⚠️ **PENDIENTE (necesita AWS):** las capturas que [`docs/infra/despliegue-ecs.md`](infra/despliegue-ecs.md) referencia y todavía no están en el repo: los 6 servicios corriendo en la consola de ECS, la tienda con productos, una orden creada y el panel de admin.

---

## Pendientes

Lo que falta para que estas tres secciones queden completas. **Ninguno es de código**: son capturas.

| # | Qué falta | Sección | ¿Necesita AWS? | Archivo sugerido |
|---|---|---|---|---|
| 1 | Captura del tablero al **cierre** (sin tareas abiertas) | 1.2 | No | `docs/tablero/04_tablero_cierre.png` |
| 2 | Corrida #13 del CD en Actions (Dev → Test → Prod en verde) | 2.1 | No | `docs/evidencia/cd/2026-11-30_actions_cd-3-ambientes-verde.png` |
| 3 | *Review deployments* esperando la aprobación de prod | 2.3 | No (sí para que el deploy termine) | `docs/evidencia/cd/<fecha>_actions_aprobacion-prod.png` |
| 4 | Consola de ECR con los 6 repos e imágenes con tag SHA | 3.2 | Sí | `docs/evidencia/infra/<fecha>_ecr_repositorios.png` |
| 5 | Consola de ECS con los 6 servicios corriendo, tienda, orden y admin | 3.3 | Sí | Los nombres que ya usa `docs/infra/despliegue-ecs.md` |

Cuando se agregue cada captura, cambiar el aviso ⚠️ **PENDIENTE** de su sección por la imagen (`![descripción](ruta)`).
