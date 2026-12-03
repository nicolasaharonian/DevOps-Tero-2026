# Tero: tienda en línea con DevOps de punta a punta

[![CI](https://github.com/nicolasaharonian/DevOps-Tero-2026/actions/workflows/ci.yml/badge.svg)](https://github.com/nicolasaharonian/DevOps-Tero-2026/actions/workflows/ci.yml)
[![CD](https://github.com/nicolasaharonian/DevOps-Tero-2026/actions/workflows/cd.yml/badge.svg)](https://github.com/nicolasaharonian/DevOps-Tero-2026/actions/workflows/cd.yml)

Tero es una tienda en línea basada en microservicios: catálogo de productos por categoría, carrito, checkout, órdenes y un panel de administración.

Este repositorio es el **obligatorio del Certificado en DevOps (ORT, agosto 2026)**. La aplicación nos llegó funcionando solo con `docker compose` en una máquina local. El trabajo del equipo fue llevarla a la nube de forma automatizada, segura y observable:

- **Contenedores optimizados**: imágenes multi-stage, mínimas (distroless) y sin usuario root.
- **CI en cada Pull Request** con quality gates de calidad, seguridad y pruebas.
- **CD Dev → Test → Prod** en AWS, con la misma imagen promovida entre ambientes y aprobación manual para producción.
- **Infraestructura como código** con Terraform modular, un archivo de variables por ambiente y state remoto en S3.
- **Serverless con propósito**: una Lambda que convierte alarmas y hallazgos de seguridad en mails legibles para el equipo.
- **Observabilidad**: dashboard de CloudWatch, 11 alarmas por ambiente y procedimientos de respuesta.

> Los nombres técnicos heredados (servicios `catalog`, `carts`, `orders`, `checkout`, variables `RETAIL_*`, usuario de base de datos `retail_user`) se mantienen tal como los dejó el equipo de desarrollo original.

## Contenido

1. [Resumen de la solución](#1-resumen-de-la-solución)
2. [Arquitectura](#2-arquitectura)
3. [Estructura del repositorio](#3-estructura-del-repositorio)
4. [Correr la aplicación en local](#4-correr-la-aplicación-en-local)
5. [Flujo de trabajo: ramas y Pull Requests](#5-flujo-de-trabajo-ramas-y-pull-requests)
6. [CI: quality gates en cada Pull Request](#6-ci-quality-gates-en-cada-pull-request)
7. [CD: promoción Dev → Test → Prod](#7-cd-promoción-dev--test--prod)
8. [Infraestructura como código (Terraform)](#8-infraestructura-como-código-terraform)
9. [Desplegar en AWS paso a paso](#9-desplegar-en-aws-paso-a-paso)
10. [Notificaciones (Lambda)](#10-notificaciones-lambda)
11. [Observabilidad](#11-observabilidad)
12. [Seguridad](#12-seguridad)
13. [Decisiones principales y limitaciones](#13-decisiones-principales-y-limitaciones)
14. [Lecciones aprendidas](#14-lecciones-aprendidas)
15. [Documentación detallada](#15-documentación-detallada)
16. [Equipo y uso de IA](#16-equipo-y-uso-de-ia)

---

## 1. Resumen de la solución

| Área | Qué usamos | Dónde está |
| ---- | ---------- | ---------- |
| Gestión del proyecto | Kanban en GitHub Projects, un issue por tarea | Pestaña *Projects* del repositorio |
| Contenedores | Dockerfile multi-stage por servicio, runtime distroless `:nonroot`, `.dockerignore` | `src/<servicio>/Dockerfile`, [docker-go.md](docs/contenedores/docker-go.md) |
| Registry | Amazon ECR, un repositorio por servicio, tags inmutables y escaneo al publicar | `infra/shared`, [ecr.md](docs/infra/ecr.md) |
| Orquestación | Amazon ECS Fargate + ALB público + ALB interno | `infra/ecs.tf`, `infra/services.tf`, [despliegue-ecs.md](docs/infra/despliegue-ecs.md) |
| Datos | RDS PostgreSQL 16 y ElastiCache Redis, en subredes privadas | `infra/modules/database`, `infra/modules/cache`, [datos.md](docs/infra/datos.md) |
| Secretos | AWS Secrets Manager (app) y GitHub Secrets (pipeline) | `infra/modules/secrets` |
| CI | GitHub Actions: build, Trivy, Gitleaks, Semgrep, SonarCloud, Newman | `.github/workflows/ci.yml` |
| CD | GitHub Actions: publicar en ECR, desplegar Dev → Test → Prod | `.github/workflows/cd.yml`, `deploy.yml`, [cd.md](docs/infra/cd.md) |
| Testing | Pruebas de integración con Postman/Newman (flujo de compra completo) | `tests/integration/`, [informe-calidad.md](docs/calidad/informe-calidad.md) |
| IaC | Terraform: 11 módulos, workspaces `dev`/`test`/`prod`, `envs/*.tfvars`, backend S3 | `infra/`, [backend.md](docs/infra/backend.md) |
| Serverless | Lambda (Python 3.12) de notificaciones por mail, con SNS y EventBridge | `infra/modules/notifications`, [notificaciones.md](docs/infra/notificaciones.md) |
| Observabilidad | CloudWatch: métricas, logs, dashboard, 11 alarmas, runbooks | `infra/modules/observability`, [observabilidad.md](docs/infra/observabilidad.md) |

---

## 2. Arquitectura

### 2.1 La aplicación

Seis microservicios en cuatro lenguajes. La UI funciona como puerta de entrada (API gateway): el navegador solo habla con la UI, y la UI reenvía `/api/catalog`, `/api/carts`, `/api/checkout` y `/api/orders` al servicio que corresponde.

```mermaid
flowchart LR
    U([Navegador]) -->|HTTP| UI["ui<br/>Node.js / Express"]
    U -->|HTTP| ADMIN["admin<br/>Node.js / Express"]

    UI --> CAT["catalog<br/>Go / Gin"]
    UI --> CARTS["carts<br/>Python / FastAPI"]
    UI --> CHK["checkout<br/>NestJS"]
    UI --> ORD["orders<br/>Go / Gin"]
    CHK --> ORD

    CAT --> PG[("PostgreSQL<br/>catalogdb · cartdb · orders")]
    CARTS --> PG
    ORD --> PG
    ADMIN --> PG
    CHK --> REDIS[("Redis")]
```

| Servicio | Lenguaje | Framework | Imagen final | Persistencia |
| -------- | -------- | --------- | ------------ | ------------ |
| **ui** | TypeScript | Express | distroless `nodejs22:nonroot` | — |
| **catalog** | Go 1.26 | Gin + GORM | distroless `static:nonroot` | PostgreSQL (`catalogdb`) |
| **carts** (carpeta `cart`) | Python 3.12 | FastAPI | `python:3.12-slim` con usuario `appuser` | PostgreSQL (`cartdb`) |
| **checkout** | TypeScript | NestJS | distroless `nodejs22:nonroot` | Redis |
| **orders** | Go 1.26 | Gin + GORM | distroless `static:nonroot` | PostgreSQL (`orders`) |
| **admin** | TypeScript | Express | distroless `nodejs22:nonroot` | PostgreSQL (todas las bases) |

### 2.2 En AWS

Todo corre en **una cuenta de AWS Academy Learner Lab** (región `us-east-1`). Cada ambiente (`dev`, `test`, `prod`) es una copia completa e independiente: su propia VPC, cluster ECS, balanceadores, base y Redis. Lo único compartido entre ambientes es ECR (la misma imagen se promueve de un ambiente al otro) y el sistema de notificaciones.

```mermaid
flowchart TB
    U([Usuarios]) -->|HTTP :80| ALB

    subgraph CUENTA["Cuenta AWS (Learner Lab) · us-east-1"]
        subgraph SHARED["Compartido (infra/shared)"]
            ECR[("ECR<br/>tero/ui, tero/catalog, ...")]
            SNS["SNS tero-alertas"] --> LAMBDA["Lambda<br/>tero-notificaciones"] --> MAIL["SNS de mail"]
        end

        subgraph AMB["Un ambiente: tero-dev / tero-test / tero-prod (infra/)"]
            subgraph PUB["Subredes públicas"]
                ALB["ALB público"]
                subgraph ECS["ECS Fargate"]
                    UI[ui]
                    ADMIN[admin]
                    CAT[catalog]
                    CARTS[carts]
                    CHK[checkout]
                    ORD[orders]
                end
            end
            subgraph PRIV["Subredes privadas (sin salida a internet)"]
                IALB["ALB interno"]
                RDS[("RDS PostgreSQL")]
                REDIS[("ElastiCache Redis")]
            end
            SM["Secrets Manager"]
            CW["CloudWatch<br/>logs · dashboard · alarmas"]
        end
    end

    ALB -->|"/admin*, /auth/*"| ADMIN
    ALB -->|"resto"| UI
    UI --> IALB
    CHK --> IALB
    IALB --> CAT & CARTS & CHK & ORD
    CAT & CARTS & ORD & ADMIN --> RDS
    CHK --> REDIS
    ECS -. imágenes .-> ECR
    ECS -. contraseñas .-> SM
    ECS -. logs y métricas .-> CW
    CW -. alarmas .-> SNS
    MAIL --> EQ([Mail del equipo])
```

**Por qué hay un ALB interno:** la idea original era que los servicios se llamaran por nombre con ECS Service Connect, pero el Learner Lab bloquea Cloud Map. El ALB interno reparte por ruta (`/catalog*`, `/carts*`, ...) y solo es accesible desde dentro de la VPC.

**Diferencias entre ambientes** (`infra/envs/*.tfvars`):

| | dev | test | prod |
| - | --- | ---- | ---- |
| VPC | `10.10.0.0/16` | `10.20.0.0/16` | `10.30.0.0/16` |
| Base de datos | `db.t3.micro`, una zona | igual que dev | `db.t3.micro` **Multi-AZ** |
| Backups de la base | 1 día | 1 día | 7 días |
| Despliegue | Automático en cada merge | Automático si dev pasó | **Aprobación manual** si test pasó |
| Pruebas después del deploy | Newman completo | Newman completo | Prueba de humo (solo lectura) |

Más detalle (red, security groups, rutas del ALB): [red.md](docs/infra/red.md) y [despliegue-ecs.md](docs/infra/despliegue-ecs.md).

---

## 3. Estructura del repositorio

```text
.
├── .github/workflows/
│   ├── ci.yml            # CI de Pull Requests (quality gates)
│   ├── cd.yml            # CD: publicar en ECR y promover Dev → Test → Prod
│   └── deploy.yml        # Despliegue en UN ambiente (lo llama cd.yml)
├── src/                  # Código de los 6 microservicios, cada uno con su Dockerfile
│   ├── ui/  catalog/  cart/  orders/  checkout/  admin/
├── tests/integration/    # Colección de Postman (Newman)
├── infra/                # Terraform
│   ├── shared/           # Lo compartido: ECR y notificaciones (se aplica una vez)
│   ├── modules/          # 11 módulos reutilizables
│   ├── envs/             # dev.tfvars, test.tfvars, prod.tfvars
│   ├── main.tf           # Arma un ambiente con los módulos
│   ├── ecs.tf  services.tf  init-db.tf  observability.tf
│   └── versions.tf       # Proveedores y backend S3
├── docs/                 # Documentación detallada, informes y evidencia
├── scripts/              # Utilidades (tablero, evidencia, resumen de Trivy)
├── docker-compose.yml    # Entorno local
├── init-db.sql           # Crea las bases y tablas iniciales
├── .env.example          # Plantilla de variables locales
├── .gitleaks.toml        # Configuración del detector de secretos
├── .trivyignore          # Excepciones de vulnerabilidades (con motivo y vencimiento)
└── sonar-project.properties
```

---

## 4. Correr la aplicación en local

### Requisitos

- [Docker](https://docs.docker.com/get-docker/) 24+
- [Docker Compose](https://docs.docker.com/compose/install/) v2.20+

### Levantarla

```bash
git clone https://github.com/nicolasaharonian/DevOps-Tero-2026.git
cd DevOps-Tero-2026
cp .env.example .env        # y reemplazar cada CHANGE_ME por un valor propio
docker compose up --build
```

| Servicio | URL |
| -------- | --- |
| Tienda | [http://localhost:8080](http://localhost:8080) |
| Admin | [http://localhost:8081](http://localhost:8081) |

> El archivo `.env` tiene contraseñas: está en `.gitignore` y nunca se sube. `.env.example` solo tiene valores de referencia.

### Comandos útiles

```bash
docker compose down                    # detener
docker compose down -v                 # detener y borrar la base (volver a empezar)
docker compose up --build <servicio>   # reconstruir un servicio
docker compose logs -f <servicio>      # ver logs de un servicio
```

### Variables de entorno

| Variable | Servicio | Para qué | Valor en local | Valor en AWS |
| -------- | -------- | -------- | -------------- | ------------ |
| `POSTGRES_USER`, `POSTGRES_PASSWORD` | catalog, carts, orders, admin | Usuario y contraseña de PostgreSQL | `.env` | Secrets Manager (`tero-<amb>/db`) |
| `ADMIN_USERNAME`, `ADMIN_PASSWORD`, `ADMIN_JWT_SECRET` | admin | Login del panel y firma de los tokens | `.env` | Secrets Manager (`tero/<amb>/admin`) |
| `RETAIL_UI_ENDPOINTS_*` | ui | URL de catalog, carts, checkout y orders | `http://<servicio>:8080` | URL del ALB interno |
| `RETAIL_*_PERSISTENCE_ENDPOINT` | catalog, carts, orders | Host y puerto de la base | `db:5432` | Endpoint de RDS |
| `RETAIL_CHECKOUT_PERSISTENCE_REDIS_URL` | checkout | URL de Redis | `redis://redis:6379` | Endpoint de ElastiCache |
| `RETAIL_CHECKOUT_ENDPOINTS_ORDERS` | checkout | URL del servicio orders | `http://orders:8080` | URL del ALB interno |

En AWS nadie escribe estas variables a mano: Terraform las arma en `infra/services.tf`, y las contraseñas las genera al azar (`random_password`) y las guarda en Secrets Manager. ECS se las inyecta a cada contenedor al arrancar. Detalle en [datos.md](docs/infra/datos.md).

---

## 5. Flujo de trabajo: ramas y Pull Requests

Usamos **GitHub Flow**: `main` es la única rama permanente y siempre está lista para desplegar. Cada cambio sale de un issue del tablero, se hace en una rama corta y entra por Pull Request.

Ejemplo con dos issues trabajados en paralelo:

```mermaid
gitGraph
    commit id: "main"
    branch feature/21-db-redis
    checkout feature/21-db-redis
    commit id: "módulo database"
    commit id: "módulo cache"
    checkout main
    branch ci/12-newman
    checkout ci/12-newman
    commit id: "colección Newman"
    checkout main
    merge ci/12-newman id: "PR squash #1" tag: "CD: dev, test, prod"
    checkout feature/21-db-redis
    commit id: "cambios pedidos en la revisión"
    checkout main
    merge feature/21-db-redis id: "PR squash #2" tag: "CD: dev, test, prod"
```

**Por qué GitHub Flow y no GitFlow:** somos 3 personas, con entregas continuas y un solo producto en producción. GitFlow (ramas `develop`, `release`, `hotfix`) agrega ramas largas y merges entre ellas que no necesitamos. Con GitHub Flow, las ramas viven 1 a 3 días, los conflictos son chicos y cada merge a `main` se despliega solo. Lo que en GitFlow resuelven las ramas `release`, acá lo resuelven los ambientes: la misma versión pasa por dev, después por test y recién con aprobación llega a prod.

| Regla | Cómo se asegura |
| ----- | --------------- |
| Nadie hace push directo a `main` | Ruleset de GitHub sobre `main` ([evidencia](docs/evidencia/git/2026-12-01_terminal_push-directo-main-rechazado.png)) |
| Todo PR necesita **1 aprobación** de alguien distinto a quien hizo el último push | Ruleset ([evidencia](docs/evidencia/git/2026-12-01_github_reglas-main.png)) |
| Todos los checks del CI tienen que estar en verde | Checks obligatorios en el ruleset |
| La rama tiene que estar al día con `main` | Ruleset: lo que se mergea es exactamente lo que se probó |
| Ramas `<tipo>/<n° issue>-<descripción>` y commits Conventional Commits | [CONTRIBUTING.md](docs/CONTRIBUTING.md) |
| Squash merge: un commit por PR en `main` | Configuración del repositorio |

---

## 6. CI: quality gates en cada Pull Request

`.github/workflows/ci.yml` corre en cada PR hacia `main` (y en cada push a `main`, para que SonarCloud tenga la foto completa). Si **cualquier** control falla, el PR queda en rojo y no se puede mergear.

```mermaid
flowchart LR
    PR(["Pull Request<br/>hacia main"]) --> B["Build de las 6 imágenes<br/>(Docker Buildx)"]
    PR --> GL["🔑 Gitleaks<br/>secretos en el código"]
    PR --> SG["🛡️ Semgrep<br/>SAST"]
    PR --> TF["🛡️ Trivy fs<br/>SCA: dependencias"]
    PR --> SQ["📊 SonarCloud<br/>quality gate"]
    PR --> NW["🧪 Newman<br/>integración con docker compose"]
    B --> TI["🛡️ Trivy image<br/>escaneo de las 6 imágenes"]

    GL & SG & TF & SQ & NW & TI --> G{"¿Todo verde<br/>+ 1 aprobación?"}
    G -->|"sí"| M(["Squash merge a main"])
    G -->|"no"| X(["PR bloqueado"])

    classDef sec fill:#ffe8e8,stroke:#d33,color:#111
    classDef qa fill:#e8f1ff,stroke:#3b6fd8,color:#111
    classDef gate fill:#fff8db,stroke:#c99a00,color:#111
    class GL,SG,TF,TI sec
    class SQ,NW qa
    class G gate
```

| Control | Herramienta | Qué hace fallar el PR |
| ------- | ----------- | --------------------- |
| Build | Docker Buildx (con caché) | Que alguna de las 6 imágenes no compile |
| Escaneo de imágenes | Trivy `image` 0.57.0 | Vulnerabilidades **HIGH o CRITICAL con arreglo disponible** |
| Dependencias (SCA) | Trivy `fs` 0.57.0 | Lo mismo, en `package.json`, `go.mod`, `requirements.txt`, etc. |
| Secretos | Gitleaks 8.21.2 | Cualquier contraseña, token o clave en el código |
| Código inseguro (SAST) | Semgrep 1.95.0 (`p/default`) | Hallazgos de severidad ERROR |
| Calidad | SonarCloud, quality gate *Sonar way* | Código nuevo con rating peor que A, más de 3 % de duplicación o hotspots sin revisar |
| Integración | Postman/Newman 6.1.3 | Cualquier aserción del flujo de compra (catálogo → carrito → checkout → orden) |

Todas las herramientas corren con versión fija y las acciones de GitHub están fijadas por SHA, para que una actualización de terceros no cambie el resultado ni meta código malicioso. Evidencia de que los gates bloquean: [Trivy](docs/evidencia/seguridad/2026-12-01_github_pr-bloqueado-trivy.png) y [Newman](docs/evidencia/testing/2026-12-01_github_pr-bloqueado-newman.png).

---

## 7. CD: promoción Dev → Test → Prod

`.github/workflows/cd.yml` corre en cada merge a `main`. La imagen se construye **una sola vez** y esa misma imagen (mismo tag) pasa por los tres ambientes: *build once, promote many*. Así, lo que llega a producción es exactamente lo que se probó en dev y test.

```mermaid
flowchart LR
    M(["Merge a main<br/>commit a1b2c3d"]) --> V["Versión<br/>tag = a1b2c3d"]
    V --> P["Publicar 6 imágenes<br/>build + 🛡️ Trivy + push a ECR"]
    P --> D["Dev<br/>terraform apply + 🧪 Newman"]
    D -->|"pasa"| T["Test<br/>terraform apply + 🧪 Newman"]
    T -->|"pasa"| A{"👤 Aprobación<br/>manual"}
    A -->|"aprobado"| PR["Prod<br/>terraform apply + prueba de humo"]

    classDef gate fill:#fff8db,stroke:#c99a00,color:#111
    class A gate
```

Cada despliegue (`deploy.yml`, el mismo para los 3 ambientes):

1. Verifica que el ambiente esté levantado (el CD no crea ambientes desde cero, para no generar costos).
2. Corre `terraform apply` con `image_tag=<sha>`: actualiza las 6 task definitions y ECS hace el deploy gradual.
3. Espera a que los 6 servicios queden estables.
4. Verifica que los 6 corren **exactamente** esa versión. Si el circuit breaker de ECS hizo rollback, este paso lo detecta y corta la promoción.
5. Prueba la tienda: Newman completo en dev y test; en prod, una prueba de humo de solo lectura para no crear compras falsas.

**Quality gates entre ambientes:** test solo arranca si dev pasó, y prod solo si test pasó **y** alguien del equipo lo aprueba (GitHub Environment `prod` con *required reviewers*).

**Rollback:** volver a correr el job del ambiente en una corrida vieja del CD, o a mano `terraform apply -var-file=envs/<amb>.tfvars -var="image_tag=<sha anterior>"`. Más en [cd.md](docs/infra/cd.md).

---

## 8. Infraestructura como código (Terraform)

Toda la infraestructura está en Terraform. Lo único creado a mano es el bucket S3 del state, porque Terraform lo necesita antes de poder guardar nada.

| Módulo | Qué crea |
| ------ | -------- |
| `network` | VPC, 2 subredes públicas y 2 privadas en 2 zonas, tablas de ruteo |
| `security` | Security groups con mínimo privilegio (ALB → servicios → base/Redis) |
| `alb` / `internal-alb` | Balanceador público (usuarios) e interno (servicio a servicio) |
| `ecs-service` | El "molde" de un microservicio: logs, task definition y servicio ECS. Se usa 6 veces |
| `database` | RDS PostgreSQL 16 y su secreto con la contraseña |
| `cache` | ElastiCache Redis |
| `secrets` | Secretos del panel admin en Secrets Manager |
| `observability` | Dashboard, 11 alarmas y consultas de Logs Insights |
| `ecr` | Repositorios de imágenes (se usa desde `infra/shared`) |
| `notifications` | SNS + Lambda + EventBridge para los mails (se usa desde `infra/shared`) |

**Cómo se separan los ambientes:**

- **Workspaces**: `dev`, `test` y `prod` comparten el código pero cada uno tiene su propio state.
- **Un `tfvars` por ambiente** (`infra/envs/`): solo cambia lo que tiene que cambiar (rango de IPs, Multi-AZ, backups).
- **Protección contra errores**: si se aplica `prod.tfvars` estando en el workspace `dev`, Terraform se niega (precondición en `infra/main.tf`).
- **Backend remoto**: bucket S3 cifrado y versionado, con bloqueo del state (`use_lockfile`) para que dos personas no apliquen a la vez. Ver [backend.md](docs/infra/backend.md).
- **Outputs con descripción**: `app_url`, `admin_url`, `image_tag` (qué versión corre), `dashboard_url`, `init_db_command`, etc.

---

## 9. Desplegar en AWS paso a paso

### Requisitos

| Herramienta | Versión | Para qué |
| ----------- | ------- | -------- |
| [Terraform](https://developer.hashicorp.com/terraform/install) | 1.10 o más nueva (el CD usa 1.14.9) | Crear la infraestructura |
| [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) | v2 | Credenciales, init de la base y verificaciones |
| AWS Academy Learner Lab | — | La cuenta. Usa el rol `LabRole` que ya trae el lab (no deja crear roles) |

Credenciales: en el Learner Lab, *AWS Details* → *Show* en AWS CLI, y copiar el bloque en `~/.aws/credentials`. **Vencen cuando termina la sesión del lab (unas 4 horas).**

### Una sola vez por cuenta

1. **Bucket del state**: crear a mano `tero-tfstate-<número de cuenta>` en `us-east-1` con versionado, cifrado y acceso público bloqueado ([backend.md](docs/infra/backend.md)). Si la cuenta es otra, cambiar el nombre del bucket en `infra/versions.tf` e `infra/shared/versions.tf`.
2. **Lo compartido (ECR + notificaciones):**

   ```bash
   cd infra/shared
   cp terraform.tfvars.example terraform.tfvars   # poner los mails del equipo
   terraform init
   terraform apply
   ```

   A cada mail le llega una confirmación de suscripción de AWS: hay que hacer clic en *Confirm subscription*.

### Levantar un ambiente (ejemplo: dev)

```bash
cd infra
terraform init
terraform workspace new dev        # solo la primera vez; después: terraform workspace select dev
terraform apply -var-file=envs/dev.tfvars    # ~15 minutos (RDS es lo más lento)
```

RDS arranca solo con la base `orders`. Para crear las otras bases y tablas se corre `init-db.sql` con una tarea de ECS (una vez cada vez que se crea RDS) y se reinician los servicios que arrancaron antes de que existieran sus bases:

```bash
$(terraform output -raw init_db_command)
aws logs tail /ecs/tero-dev/init-db          # 1-2 min después: CREATE DATABASE, CREATE TABLE
for s in catalog carts admin; do
  aws ecs update-service --cluster tero-dev-cluster --service $s --force-new-deployment
done
```

Unos minutos después:

```bash
terraform output app_url         # la tienda
terraform output admin_url       # el panel de administración (usuario admin)
terraform output dashboard_url   # el dashboard de CloudWatch
```

Para test o prod es lo mismo, cambiando `dev` por `test` o `prod` en el workspace, el `tfvars` y el nombre del cluster.

### Que el CD despliegue solo

Configurar una vez en GitHub (*Settings*):

| Dónde | Qué |
| ----- | --- |
| *Secrets and variables → Actions* | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` (del Learner Lab; **actualizarlos antes de cada corrida**, porque vencen) y `SONAR_TOKEN` |
| *Environments* | `dev`, `test` y `prod`; en `prod`, *Required reviewers* con los integrantes del equipo |

Con eso, cada merge a `main` despliega solo. Si el ambiente no está levantado, el job falla con un mensaje claro: se levanta con los pasos de arriba y se hace *Re-run failed jobs*.

### Bajar un ambiente (cuidar el crédito)

RDS, Redis, los ALB y las tareas de ECS cobran por hora **aunque el lab esté cerrado**. Al terminar:

```bash
cd infra
terraform workspace select dev
terraform destroy -var-file=envs/dev.tfvars
```

No se borran ECR, las notificaciones (`infra/shared`) ni el bucket del state.

---

## 10. Notificaciones (Lambda)

Las alarmas de CloudWatch y los hallazgos del escaneo de ECR llegan como JSON crudo, difícil de leer. Una **Lambda en Python** los convierte en un mail claro para el equipo, con asunto (`[ALARM] tero-prod-errores-5xx`, `[ECR] Vulnerabilidades en tero/ui`), qué pasó, por qué y el link a la consola.

```mermaid
flowchart LR
    A["Alarmas de CloudWatch<br/>dev / test / prod"] --> IN["SNS tero-alertas"]
    ECR["Escaneo de ECR"] --> EB["EventBridge<br/>solo CRITICAL / HIGH"] --> IN
    IN --> L["Lambda<br/>tero-notificaciones"] --> OUT["SNS de mail"] --> M([Mails del equipo])
```

Detalle, cómo probarla y costos: [notificaciones.md](docs/infra/notificaciones.md).

---

## 11. Observabilidad

Todo con **Amazon CloudWatch** (lab T10/01 del curso): ECS ya publica ahí sus métricas sin instalar nada.

- **Métricas**: Container Insights (CPU, memoria, tareas por servicio), ALB (pedidos, errores, latencia), RDS y Redis.
- **Logs centralizados**: un grupo por servicio, `/ecs/tero-<amb>/<servicio>`, y consultas guardadas de Logs Insights.
- **Dashboard** `tero-<amb>`: tráfico, errores, latencia, recursos y estado de la base.
- **11 alarmas por ambiente**, con aviso por mail al entrar en alarma y al volver a OK:

| Alarma | Se dispara cuando |
| ------ | ----------------- |
| `<servicio>-sin-tareas-sanas` (×6) | Un servicio tiene 0 tareas sanas durante 3 minutos |
| `errores-5xx` | Más del 5 % de los pedidos fallan con 5xx, dos ventanas de 5 min seguidas |
| `latencia-alta` | El p95 del tiempo de respuesta supera 2 s |
| `cpu-alta` / `memoria-alta` | Algún servicio pasa el 80 % de CPU o el 85 % de memoria |
| `admin-accesos-rechazados` | Más de 20 respuestas 4xx del panel en 5 min (posible fuerza bruta) |

Cada alarma tiene su **procedimiento de respuesta (runbook)**: qué mirar primero, cómo diagnosticar y cómo resolver. Ver [observabilidad.md](docs/infra/observabilidad.md).

---

## 12. Seguridad

| Riesgo | Control |
| ------ | ------- |
| Contraseñas en el repositorio | `.env` ignorado, Gitleaks en cada PR, contraseñas generadas por Terraform y guardadas en Secrets Manager |
| Dependencias o imágenes vulnerables | Trivy `fs` e `image` en CI y CD, escaneo de ECR al publicar, mail ante hallazgos CRITICAL/HIGH |
| Código inseguro | Semgrep (SAST) y SonarCloud |
| Contenedores con privilegios | Imágenes mínimas, usuario no root |
| Acceso a la base y a Redis | Subredes privadas, security groups que solo aceptan tráfico de los servicios |
| Cambios sin revisar | Ruleset de `main`: PR obligatorio, 1 aprobación, checks en verde |
| Pipeline con más permisos de los necesarios | `permissions: contents: read`, solo los 3 secretos de AWS se pasan al deploy, acciones fijadas por SHA |

Hallazgos, remediaciones y excepciones vigentes: [informe-seguridad.md](docs/seguridad/informe-seguridad.md). Calidad y pruebas: [informe-calidad.md](docs/calidad/informe-calidad.md).

---

## 13. Decisiones principales y limitaciones

| Decisión | Por qué |
| -------- | ------- |
| ECS Fargate en vez de EKS | 6 servicios no justifican operar Kubernetes. Fargate no tiene servidores que mantener y el Learner Lab limita EKS |
| Sin NAT Gateway | Cuesta por hora aunque no se use. Las tareas de ECS van en subredes públicas con IP pública (la necesitan para bajar las imágenes de ECR), pero su security group solo acepta tráfico que venga de los balanceadores. La base y Redis sí están en subredes privadas, sin salida a internet |
| ALB interno en vez de Service Connect | El Learner Lab bloquea Cloud Map |
| Contraseña de la base con `random_password` sin caracteres especiales | La rotación automática de RDS cambiaba la contraseña cada 7 días y un `$` rompía la configuración de catalog |
| Una cuenta y 3 workspaces | El Learner Lab da una cuenta por persona y las credenciales vencen. Ver limitaciones |
| CloudWatch en vez de Prometheus + Grafana | ECS ya publica en CloudWatch; Prometheus está pensado para Kubernetes |
| Notificaciones por mail | No hace falta ninguna cuenta externa (Slack, etc.) ni guardar un webhook como secreto |

**Limitaciones conocidas** (lo que haríamos distinto en una empresa real):

- **Una cuenta por ambiente.** Lo ideal es separar prod en otra cuenta de AWS, para que un error en dev no pueda tocar producción. Con Learner Lab usamos una sola cuenta y la separación es por VPC, workspace y nombres.
- **Credenciales temporales del lab.** Hay que actualizar los secretos de GitHub antes de cada corrida del CD. En una cuenta real se usaría OIDC entre GitHub y AWS, sin claves guardadas.
- **HTTP sin HTTPS.** No hay dominio propio para emitir un certificado. En producción real iría HTTPS con ACM en el ALB.
- **Logs en texto plano.** Están centralizados en CloudWatch, pero los servicios no escriben JSON estructurado; cambiarlo implica tocar el código de los 6 servicios.
- **Los ambientes no quedan prendidos.** Se levantan para probar o para la demo y se destruyen para no gastar el crédito.

---

## 14. Lecciones aprendidas

- **Los tags inmutables de ECR protegen, pero hay que contemplarlos.** El primer re-run del CD falló porque intentaba volver a subir una imagen con el mismo tag. Se agregó un paso que detecta si la versión ya está publicada.
- **Un carácter puede romper un servicio.** Una contraseña con `$` hacía fallar a catalog al leer su configuración. Desde entonces las contraseñas se generan sin caracteres especiales.
- **RDS no corre scripts de inicio como el Postgres de docker compose.** Hubo que agregar una tarea de ECS que corre `init-db.sql` contra la base.
- **Probar en la plataforma real cuanto antes.** Service Connect, la creación de roles y algunos servicios están bloqueados en el Learner Lab; lo descubrimos al aplicar, no al diseñar.
- **Los gates tienen que poder fallar.** Provocamos fallas a propósito (una vulnerabilidad, una prueba rota) para comprobar que el PR realmente se bloquea.
- **Las vulnerabilidades aparecen sin tocar el código.** Una CVE nueva en una dependencia de `ui` puso el CI de `main` en rojo de un día para el otro: el escaneo tiene que correr siempre, no solo cuando cambia algo.
- **Destruir también es parte del trabajo.** RDS, Redis y los ALB siguen cobrando con el lab cerrado.

---

## 15. Documentación detallada

| Documento | Contenido |
| --------- | --------- |
| [planificacion-cicd-contenedores.md](docs/planificacion-cicd-contenedores.md) | Secciones 1 a 3 de la letra: tablero Kanban y su evolución, pipelines y quality gates, contenedores, con la evidencia de cada requisito |
| [CONTRIBUTING.md](docs/CONTRIBUTING.md) | Ramas, commits, flujo de PR y reglas de revisión |
| [docs/infra/red.md](docs/infra/red.md) | VPC, subredes y security groups |
| [docs/infra/backend.md](docs/infra/backend.md) | Backend S3 y workspaces |
| [docs/infra/ecr.md](docs/infra/ecr.md) | Registry de imágenes |
| [docs/infra/datos.md](docs/infra/datos.md) | RDS, Redis, secretos e inicialización de la base |
| [docs/infra/despliegue-ecs.md](docs/infra/despliegue-ecs.md) | ECS, balanceadores, levantar y bajar ambientes |
| [docs/infra/cd.md](docs/infra/cd.md) | Pipeline de despliegue y rollback |
| [docs/infra/notificaciones.md](docs/infra/notificaciones.md) | Lambda de notificaciones |
| [docs/infra/observabilidad.md](docs/infra/observabilidad.md) | Dashboard, alarmas y runbooks |
| [docs/contenedores/docker-go.md](docs/contenedores/docker-go.md) | Optimización de imágenes |
| [docs/calidad/informe-calidad.md](docs/calidad/informe-calidad.md) | Informe de calidad y pruebas |
| [docs/seguridad/informe-seguridad.md](docs/seguridad/informe-seguridad.md) | Informe de seguridad |
| [docs/evidencia/](docs/evidencia/) | Capturas y salidas de las herramientas |

---

## 16. Equipo y uso de IA

**Equipo:** Nicolás, Bruno y Gaston.

### Uso de inteligencia artificial

Durante el proyecto el equipo usó asistentes de IA como apoyo:

| Herramienta | Quién | Para qué |
| ----------- | ----- | -------- |
| Claude (Anthropic) | Gaston | Explicar conceptos y comandos (Terraform, AWS, GitHub Actions, Docker), proponer borradores de módulos de Terraform, workflows y documentación, revisar Pull Requests y diagnosticar fallas del pipeline |
| ChatGPT (OpenAI) | Nicolás | Explicar conceptos y tecnologías (Linux, Docker, Kubernetes, AWS, Terraform, ECS, ECR, VPC, ALB y CI/CD); diseñar, generar y revisar configuraciones de infraestructura como código; desarrollar y depurar workflows de GitHub Actions; implementar controles de seguridad y calidad con Gitleaks, Semgrep, Trivy y SonarCloud; analizar logs y diagnosticar errores de infraestructura, credenciales y pipelines; asistir en la gestión de Git y GitHub (ramas, commits, Pull Requests, Issues y Kanban); proponer soluciones técnicas, explicar sus fundamentos y acompañar la implementación y validación de los cambios |
| Claude (Anthropic) | Bruno | Explicar conceptos y herramientas (Lambda y serverless en Terraform, Checkov, DAST, NAT Gateway frente a ALB interno y su costo, métricas de CloudWatch); armar el script `scripts/evidencia.sh` para correr los controles en local; redactar borradores de los informes de seguridad y calidad y la guía de capturas de evidencia; interpretar los resultados de Gitleaks, Semgrep, Trivy, Newman y SonarCloud; diagnosticar las vulnerabilidades nuevas (`cross-spawn`, zlib1g, libzstd1) y el bloqueo del age gate de Yarn; y guiar los comandos de Git y Terraform |

**Cómo se controló lo generado:**

- Nada entró directo a `main`: todo pasó por un Pull Request con revisión de otro integrante y por los mismos quality gates del CI (Gitleaks, Semgrep, Trivy, SonarCloud, Newman).
- La infraestructura se probó aplicándola en el Learner Lab. Varias propuestas iniciales no funcionaron ahí (Service Connect, roles de IAM, la contraseña administrada de RDS) y el equipo las corrigió.
- Las decisiones de diseño (GitHub Flow, ECS Fargate, una cuenta con 3 workspaces, CloudWatch, Lambda por mail) las tomó el equipo según lo visto en los laboratorios del curso y las restricciones del Learner Lab.
- Cada integrante puede explicar y modificar cualquier parte del repositorio. La IA se usó para aprender y avanzar más rápido, no para reemplazar el entendimiento.
