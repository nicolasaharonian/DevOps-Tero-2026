# Informe de seguridad (DevSecOps)

Este informe cubre la sección 5 de la letra: qué controles de seguridad se integraron, qué encontraron, qué se corrigió y qué excepciones quedan con su justificación. La parte de calidad de código (sección 4) está en [`docs/calidad/informe-calidad.md`](../calidad/informe-calidad.md).

**Estado al 01/12/2026:** el pipeline bloquea cualquier vulnerabilidad HIGH o CRITICAL con arreglo disponible, cualquier secreto en el código y cualquier hallazgo de Semgrep de severidad ERROR. Todos los hallazgos bloqueantes encontrados al incorporar las herramientas fueron corregidos. Las excepciones que quedan están documentadas en la sección 4.

## 1. Observaciones del auditor y cómo se resolvieron

| Observación preliminar del auditor                                                   | Control aplicado                                                                                                                                                                                                     | Dónde               |
| ------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------- |
| Contraseñas de la base y credenciales del panel escritas en archivos del repositorio | Se quitaron del código (#30). En local van en `.env` (en `.gitignore`, con `.env.example` sin valores reales). En AWS las genera Terraform y se guardan en Secrets Manager. Gitleaks bloquea cualquier secreto nuevo | Sección 3.1         |
| Imágenes construidas en un solo paso, sobre imágenes completas y como root           | Builds multi-stage, imágenes distroless/slim y usuario no-root (#31, #33, #34)                                                                                                                                       | Sección 3.4         |
| Base de datos y Redis publicados en puertos del host                                 | Se quitaron los puertos del `docker-compose.yml` (#45). En AWS viven en subredes privadas y solo aceptan tráfico de las tareas de ECS                                                                                | Secciones 3.4 y 3.6 |
| Sin análisis de código ni de dependencias                                            | Semgrep (SAST), Trivy (SCA e imágenes), Gitleaks (secretos), SonarCloud (calidad) y Checkov (IaC, manual)                                                                                                            | Sección 2           |
| No se sabe qué versión corre                                                         | Imágenes con tag inmutable = SHA del commit, escaneadas antes de publicarse                                                                                                                                          | Sección 3.6         |

## 2. Controles integrados en el pipeline

Todas las herramientas corren con su imagen Docker oficial y una versión fija (`docker run <herramienta>:<versión>`), así el resultado es reproducible y no depende de acciones de terceros.

| Control                | Herramienta                         | Qué analiza                                                                   | Cuándo                                  | Umbral que bloquea (quality gate)                                              |
| ---------------------- | ----------------------------------- | ----------------------------------------------------------------------------- | --------------------------------------- | ------------------------------------------------------------------------------ |
| Secretos               | Gitleaks v8.21.2                    | Todo el repositorio                                                           | Cada PR                                 | Cualquier secreto detectado                                                    |
| SAST                   | Semgrep 1.95.0, reglas `p/default`  | Código de los 6 servicios, Dockerfiles, workflows                             | Cada PR                                 | Hallazgos de severidad ERROR                                                   |
| SCA                    | Trivy 0.57.0 en modo `fs`           | Dependencias (`go.mod`, `yarn.lock`, `package-lock.json`, `requirements.txt`) | Cada PR                                 | CVE HIGH/CRITICAL con arreglo disponible (`--ignore-unfixed`)                  |
| Imágenes               | Trivy 0.57.0 en modo `image`        | Las 6 imágenes construidas                                                    | Cada PR y antes de publicar en ECR (CD) | Mismo criterio que SCA. Si falla, la imagen no se sube y no se despliega nada  |
| Calidad y hotspots     | SonarCloud (quality gate Sonar way) | Código de los 6 servicios                                                     | Cada PR y cada merge a main             | Gate en "Failed" (incluye 100% de security hotspots nuevos revisados)          |
| Escaneo en el registro | ECR `scan_on_push`                  | Cada imagen al publicarse                                                     | En AWS                                  | No bloquea: si hay HIGH/CRITICAL, EventBridge → Lambda manda un mail al equipo |
| IaC                    | Checkov                             | Módulos de Terraform                                                          | Manual                                  | Informativo (hallazgos justificados en los docs de cada módulo)                |

El ruleset de `main` exige que todos los checks del CI estén en verde y que la rama esté al día antes de mergear, así que el commit que llega al CD es exactamente el que pasó estos controles.

```mermaid
flowchart LR
    PR([Pull request]) --> GL[Gitleaks<br/>secretos]
    PR --> SG[Semgrep<br/>SAST]
    PR --> TF[Trivy fs<br/>SCA]
    PR --> B[Build] --> TI[Trivy image]
    PR --> SC[SonarCloud<br/>quality gate]
    GL & SG & TF & TI & SC --> OK{¿Todo verde?}
    OK -->|no| X[PR bloqueado]
    OK -->|sí| M[Merge a main]
    M --> CD[CD: build + Trivy image]
    CD -->|sin HIGH/CRITICAL| ECR[Push a ECR<br/>scan_on_push]
    ECR --> ENV[Dev → Test → Prod]

    classDef stop fill:#fdecec,stroke:#d64545,color:#111
    classDef gate fill:#fff8db,stroke:#c99a00,color:#111
    class X stop
    class OK gate
```

### Criterio del gate de vulnerabilidades

La letra pide un quality gate que bloquee ante vulnerabilidades CRITICAL o HIGH "sin parche disponible". El pipeline aplica el criterio inverso: **bloquea las que tienen arreglo disponible** (`--ignore-unfixed`) y deja visibles, sin bloquear, las que todavía no lo tienen.

Motivo: si una vulnerabilidad no tiene parche, bloquear el pipeline no la resuelve. Solo impide desplegar cualquier otro cambio, incluso una corrección de seguridad urgente. El caso concreto es la imagen de carts: 47 vulnerabilidades HIGH en paquetes base de Debian 13 (`util-linux`, `ncurses`, `systemd`, `perl-base`) que Debian todavía no corrigió. Con el criterio literal, ningún cambio de carts podría desplegarse hasta que Debian publique los arreglos, y el equipo no puede hacer nada para acelerarlo.

Con el criterio aplicado:

- Lo que **se puede** corregir, se corrige antes de mergear: el gate obliga a actualizar.
- Lo que **no se puede** corregir queda reportado en cada corrida y se vuelve bloqueante automáticamente el día que exista el arreglo.
- Cuando el arreglo existe pero no se puede aplicar (caso zlib1g en distroless), se registra una excepción con motivo y fecha de vencimiento (sección 4).

En resumen: bloquear lo accionable y documentar lo que no.

## 3. Hallazgos y remediaciones

### 3.1 Secretos (Gitleaks)

| Hallazgo                                                                                           | Remediación                                                                                                                                                                          | PR  |
| -------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | --- |
| Contraseña de Postgres y credenciales del panel admin escritas en `docker-compose.yml` y el README | Se reemplazaron por variables (`${POSTGRES_PASSWORD}`, etc.) leídas de `.env`, que está en `.gitignore`. Se agregó `.env.example` con valores de ejemplo. Las contraseñas se rotaron | #30 |
| Prueba de detección                                                                                | Se subió un secreto de prueba en una rama: Gitleaks falló el build. Luego se quitó                                                                                                   | #37 |

Excepciones (`.gitleaks.toml`), las dos son falsos positivos:

| Qué                                                             | Por qué no es un secreto                                                                                                               |
| --------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| `.yarn/releases/`                                               | Binario oficial de Yarn versionado en el repo. Contiene una API key pública de solo lectura de Algolia, propia de Yarn                 |
| Project key de SonarCloud (`nicolasaharonian_DevOps-Tero-2026`) | Identificador público del proyecto (aparece en la URL de sonarcloud.io). El secreto real, `SONAR_TOKEN`, está en los secrets de GitHub |

En AWS ninguna contraseña está en el código ni en los tfvars: Terraform las genera (`random_password`) y las guarda en Secrets Manager, y ECS las inyecta al contenedor al arrancar (ver [`docs/infra/datos.md`](../infra/datos.md)).

**Historial de Git:** Gitleaks corre en modo `dir` (archivos actuales), así que las contraseñas originales siguen en commits anteriores al #30. No se reescribió el historial porque esas contraseñas eran solo de desarrollo local, se rotaron y no se usan en ningún ambiente.

### 3.2 SAST (Semgrep)

Primer análisis: 8 hallazgos en 4 archivos. Después de la remediación: 0.

| #   | Regla                               | Dónde                                                          | Riesgo                                                                         | Remediación                                                                                                                                        |
| --- | ----------------------------------- | -------------------------------------------------------------- | ------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1-5 | `github-actions-mutable-action-tag` | `.github/workflows/ci.yml` (5 `uses:` con `@v4`, `@v3`, `@v6`) | Supply chain: el dueño de la acción puede mover el tag a código malicioso      | Corregido: todas las acciones fijadas por SHA de 40 caracteres, con la versión en un comentario. Se aplicó también a `cd.yml` y `deploy.yml`       |
| 6   | `yarn-missing-minimal-age-gate`     | `src/checkout/.yarnrc.yml`                                     | Instalar una versión recién publicada (y posiblemente maliciosa) de un paquete | Corregido: `npmMinimalAgeGate: "7d"`                                                                                                               |
| 7-8 | `missing-integrity`                 | `src/ui/public/index.html` y `src/admin/public/index.html`     | Recurso externo sin hash de integridad                                         | Falso positivo: el `<link>` señalado es el favicon, un SVG embebido en una URI `data:`, no un archivo externo. Marcado con `nosemgrep` y el motivo |

### 3.3 Dependencias e imágenes (Trivy)

Primer análisis (HIGH y CRITICAL; detalle por librería en [`trivy-resumen.md`](../evidencia/seguridad/trivy-resumen.md)):

| Análisis                   | CRITICAL | HIGH | Sin arreglo publicado |
| -------------------------- | -------- | ---- | --------------------- |
| Dependencias del repo (fs) | 6        | 69   | 0                     |
| Imagen ui                  | 1        | 6    | 0                     |
| Imagen catalog             | 3        | 49   | 0                     |
| Imagen carts               | 0        | 52   | 47                    |
| Imagen orders              | 2        | 43   | 0                     |
| Imagen checkout            | 2        | 29   | 0                     |
| Imagen admin               | 1        | 6    | 0                     |

Remediaciones aplicadas:

| Servicio             | Causa principal                                                                                     | Remediación                                                                                                                            | PR  |
| -------------------- | --------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- | --- |
| catalog, orders (Go) | Go 1.24 (23 CVE en la librería estándar), pgx 5.6.0 (CRITICAL), grpc, x/crypto, x/net, x/text, otel | Imagen de build `golang:1.27-alpine`; pgx 5.9.0, grpc 1.83.2, x/crypto 0.58.0, x/net 0.62.0, x/text 0.43.0, otel 1.44.0                | #41 |
| checkout (NestJS)    | proxy-addr (CRITICAL), multer, brace-expansion, js-yaml, lodash, etc. (transitivas)                 | NestJS actualizado a ^11 y `resolutions` en `package.json` para forzar multer 2.5.0 y lodash 4.18.0                                    | #42 |
| carts (Python)       | starlette 0.38.6 (vía FastAPI)                                                                      | fastapi 0.162.0, pydantic 2.14.3 y prometheus-fastapi-instrumentator 8.1.0 (la versión anterior era incompatible con la nueva FastAPI) | #43 |
| ui, admin, checkout  | libssl3 vulnerable en `distroless/nodejs22-debian12`                                                | Imagen base `distroless/nodejs22-debian13`, que trae OpenSSL corregido                                                                 | #44 |
| carts                | zlib1g y otros paquetes del sistema en `python:3.12-slim`                                           | `apt-get upgrade` en la etapa final del Dockerfile                                                                                     | #44 |
| checkout (NestJS)    | `cross-spawn` 7.0.6 (CRITICAL, CVE-2026-137199, publicada a fines de noviembre)                     | `resolutions` en `package.json` para forzar `cross-spawn` 7.1.0, con excepción temporal al age gate de Yarn (sección 4)                | #67 |

**Resultado:** 0 vulnerabilidades HIGH/CRITICAL con arreglo disponible. El CI y el CD pasan el gate de Trivy.

### 3.4 Contenedores

| Práctica              | Antes                                                       | Después                                                                  | PR            |
| --------------------- | ----------------------------------------------------------- | ------------------------------------------------------------------------ | ------------- |
| Imagen base           | Imágenes completas (golang, node, python)                   | distroless para Go y Node; `python:3.12-slim` para carts                 | #31, #33, #34 |
| Build                 | Un solo paso: compilador y herramientas en la imagen final  | Multi-stage: la imagen final solo lleva el binario o el código compilado | #31, #33, #34 |
| Usuario               | root                                                        | `nonroot` (distroless) o usuario sin privilegios (carts)                 | #31, #33, #34 |
| Puertos de DB y Redis | Publicados en el host                                       | Sin publicar: solo accesibles en la red interna de compose               | #45           |
| Metadatos             | Sin etiquetas                                               | Etiquetas OCI (origen, versión)                                          | #45           |
| `.dockerignore`       | No existía: todo el directorio entraba al contexto de build | Uno por servicio                                                         | #31, #33, #34 |

Cómo quedó cada imagen:

| Servicio            | Etapa de build          | Imagen final                                  | Usuario   | Tamaño antes → después                                                                    |
| ------------------- | ----------------------- | --------------------------------------------- | --------- | ----------------------------------------------------------------------------------------- |
| ui, admin, checkout | `node:22-bookworm-slim` | `gcr.io/distroless/nodejs22-debian13:nonroot` | `nonroot` | Sin medición previa → 222 / 219 / 303 MB en disco                                         |
| catalog, orders     | `golang:1.27-alpine`    | `gcr.io/distroless/static-debian12:nonroot`   | `nonroot` | 570 → 18,6 MB y 499 → 15,4 MB (−97 %, ver [`docker-go.md`](../contenedores/docker-go.md)) |
| carts               | `python:3.12-slim`      | `python:3.12-slim`                            | `appuser` | Sin medición previa → 265 MB en disco                                                     |

Los tamaños salen de `docker images` (medición del 01/12/2026 en [`04_tamano-imagenes.txt`](../evidencia/corridas/2026-12-01/04_tamano-imagenes.txt)). Para catalog y orders se compara el tamaño de imagen antes y después; para el resto no se midió el tamaño anterior a la optimización.

### 3.5 Infraestructura como código (Checkov)

Se corrió Checkov sobre los módulos de base de datos, caché, secretos y notificaciones. Los hallazgos que quedan son decisiones tomadas, cada una justificada en el documento del módulo:

| Documento                                                    | Ejemplos de checks no aplicados                                                                                                                                                       |
| ------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`docs/infra/datos.md`](../infra/datos.md)                   | Multi-AZ y protección contra borrado solo en prod; Performance Insights y Enhanced Monitoring (requieren roles de IAM que el Learner Lab no permite); SSL obligatorio (ver sección 5) |
| [`docs/infra/notificaciones.md`](../infra/notificaciones.md) | Cifrado de SNS con KMS propio (CloudWatch y EventBridge no pueden publicar con la clave administrada, y una propia tiene costo); retención de logs de 1 año                           |

### 3.6 Seguridad de la plataforma en AWS

| Control            | Implementación                                                                                                                                                                                                                    |
| ------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Exposición mínima  | Solo el ALB público acepta tráfico de internet. catalog, carts, orders y checkout solo son accesibles por el ALB interno. RDS y Redis están en subredes privadas y solo aceptan tráfico de `ecs-sg`                               |
| Reglas de red      | Security groups que se referencian entre sí (no por IP). Sin tráfico directo entre servicios (ver [`docs/infra/red.md`](../infra/red.md))                                                                                         |
| Secretos           | Secrets Manager, inyectados por ECS. Nunca en imágenes, variables comunes ni repositorio                                                                                                                                          |
| State de Terraform | Bucket S3 con cifrado y sin acceso público                                                                                                                                                                                        |
| Imágenes           | ECR con tags inmutables (una versión publicada no se puede reemplazar), `scan_on_push` y aviso por mail ante hallazgos HIGH/CRITICAL                                                                                              |
| Despliegue         | Solo imágenes que pasaron Trivy; aprobación manual para prod; solo desde `main`. Después de cada deploy se verifica que los 6 servicios corran exactamente el tag desplegado (detecta un rollback silencioso del circuit breaker) |

Pipeline (supply chain):

- Acciones de GitHub fijadas por SHA.
- `permissions: contents: read` (mínimo privilegio).
- Los valores externos pasan por `env:` y no se interpolan en los `run:`, para evitar inyección de comandos.
- El workflow reutilizable de deploy recibe solo las 3 credenciales de AWS, no todos los secrets del repo.

## 4. Excepciones vigentes

| Excepción                                                                                                                     | Herramienta            | Justificación                                                                                                                                                                                                                                                     | Revisión                                                                                      |
| ----------------------------------------------------------------------------------------------------------------------------- | ---------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| `.yarn/releases/` y project key de Sonar                                                                                      | Gitleaks               | Falsos positivos (sección 3.1)                                                                                                                                                                                                                                    | Permanente                                                                                    |
| `nosemgrep` en el favicon de ui y admin                                                                                       | Semgrep                | Falso positivo: SVG embebido, no es un recurso externo                                                                                                                                                                                                            | Permanente                                                                                    |
| `--ignore-unfixed` (47 CVE HIGH en paquetes del sistema de `python:3.12-slim`: util-linux, ncurses, systemd, perl-base, etc.) | Trivy                  | Debian todavía no publicó la corrección: no hay versión a la que actualizar. Ver "Criterio del gate" en la sección 2                                                                                                                                              | Automática: Trivy los vuelve a reportar como bloqueantes cuando haya arreglo                  |
| CVE-2026-85091 (zlib1g) y CVE-2026-124851 (libzstd1) en `distroless/nodejs22-debian13` (ui, admin, checkout)                  | Trivy (`.trivyignore`) | Debian publicó la corrección (deb13u1), pero Google todavía no reconstruyó la imagen distroless, y distroless no tiene gestor de paquetes para aplicar el parche. libzstd1 también aparece en carts; ahí lo corrige el `apt-get upgrade` al reconstruir sin caché | **Quitada el 14/12/2026** (junto con las dos de OpenSSL, CVE-2026-107494 y CVE-2026-124709, agregadas el 05/12): Google reconstruyó la imagen distroless con las versiones corregidas |
| `npmPreapprovedPackages: cross-spawn@7.1.0` en `src/checkout/.yarnrc.yml`                                                     | Yarn (age gate)        | `cross-spawn` 7.1.0 corrige CVE-2026-137199 (CRITICAL), pero se publicó el 28/11 y el age gate de 7 días no dejaba instalarla. Se priorizó aplicar el arreglo                                                                                                     | Quitar después del 05/12/2026                                                                 |

Las excepciones de `.trivyignore` llevan fecha de vencimiento (`exp:`): pasada la fecha, Trivy las vuelve a reportar y el pipeline se bloquea, lo que obliga a revisarlas. Así una excepción temporal no queda olvidada.

**El ciclo funcionando (01/12/2026).** La excepción original de zlib1g (CVE-2026-76844 y CVE-2026-85091) venció el 22/11. Al correr los controles el 01/12, Trivy volvió a reportar CVE-2026-85091 y además encontró dos vulnerabilidades publicadas después de la última corrida en verde: CVE-2026-124851 (libzstd1, HIGH) y CVE-2026-137199 (`cross-spawn`, CRITICAL). El pipeline quedó bloqueado. Se corrigió `cross-spawn` con una `resolution` a 7.1.0, se renovó la excepción de zlib1g y se agregó la de libzstd1 con motivo y vencimiento, y CVE-2026-76844 se quitó porque ya no aparecía. La evidencia de la corrida corregida está en [`corridas/2026-12-01/`](../evidencia/corridas/2026-12-01/).

## 5. Riesgos aceptados y recomendaciones

Riesgos conocidos que no se corrigieron, por restricciones del Learner Lab o por estar fuera del alcance:

| Riesgo                                                                       | Por qué se aceptó                                                                                                     | Recomendación                                                                                                                     |
| ---------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| `LabRole` con más permisos de los necesarios                                 | El Learner Lab no permite crear roles de IAM                                                                          | Un rol por servicio, con acceso solo a sus secretos y su grupo de logs                                                            |
| Tareas de ECS con IP pública                                                 | Sin NAT Gateway (costo), es la única forma de bajar imágenes de ECR. Su security group solo acepta tráfico de los ALB | NAT Gateway o VPC Endpoints y tareas en subredes privadas                                                                         |
| Solo HTTP                                                                    | Sin dominio propio no se puede emitir un certificado                                                                  | Dominio + certificado de ACM + listener 443, con redirección del 80                                                               |
| Panel `/admin` accesible desde internet (protegido con usuario y contraseña) | Necesario para la demo                                                                                                | Restringir por IP con una condición en la regla del ALB, o AWS WAF                                                                |
| SSL desactivado entre los servicios y RDS                                    | catalog y orders tienen `sslmode=disable` fijo en el código. El tráfico no sale de la VPC                             | Pasar los servicios a `sslmode=require` y activar `rds.force_ssl`                                                                 |
| Redis sin contraseña ni cifrado en tránsito                                  | Subred privada, solo accesible desde ECS                                                                              | Activar AUTH y TLS (`rediss://`, ya soportado por checkout)                                                                       |
| Contraseñas en el state de Terraform                                         | El state está cifrado en S3                                                                                           | Argumentos write-only + `ephemeral` para que no queden en el state                                                                |
| Rotación de contraseñas manual                                               | La rotación automática requiere una Lambda propia                                                                     | Lambda de rotación de Secrets Manager                                                                                             |
| Un único `ecs-sg` para los 6 servicios                                       | Más simple de operar                                                                                                  | Un security group por servicio (por ejemplo, que solo los que usan la base lleguen a RDS)                                         |
| Sin WAF ni límite de pedidos                                                 | Fuera del alcance                                                                                                     | AWS WAF en el ALB público, con reglas administradas y rate limiting                                                               |
| Sin análisis dinámico (DAST)                                                 | La letra no lo exige; los controles estáticos cubren la sección 5                                                     | OWASP ZAP baseline contra la app levantada en el CI, primero informativo y bloqueante después de agregar los headers de seguridad |
| Checkov corre a mano                                                         | Se priorizaron los controles que exige la letra                                                                       | Checkov en el CI sobre todo `infra/`, con las excepciones marcadas con `#checkov:skip` en el código                               |

## 6. Interpretación de los resultados

Al incorporar las herramientas, los análisis sumaban 15 hallazgos críticos y más de 250 altos (una misma librería puede contarse dos veces: en las dependencias y en la imagen que la incluye). Casi todas venían de dos causas: dependencias desactualizadas (en especial la librería estándar de Go 1.24 y pgx) e imágenes base viejas (libssl3 en Debian 12). No eran fallas del código de Tero, sino falta de mantenimiento: nadie actualizaba las dependencias porque nadie las miraba.

Con actualizaciones puntuales, la mayoría sin tocar código de la aplicación, el número de hallazgos bloqueantes bajó a cero. Lo que queda son paquetes del sistema operativo sin parche publicado, que el pipeline vuelve a bloquear apenas exista el arreglo. Semgrep encontró riesgos de supply chain en el propio pipeline (acciones sin fijar) más que en el código, y Gitleaks confirmó que el repositorio ya no tiene credenciales.

La principal recomendación es operativa: el valor de estos controles depende de que corran siempre. El equipo de Tero no debería desactivar un gate para "destrabar" un PR, sino corregir la causa o registrar una excepción con motivo y vencimiento, como se hizo con zlib1g. Como mejoras de infraestructura, las más importantes son HTTPS, restringir el acceso a `/admin` y reemplazar `LabRole` por roles de mínimo privilegio en una cuenta real.

## 7. Evidencia

### Resultados de las herramientas

| Qué                                                                                         | Archivo                                                                                                                                                                                                      |
| ------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Gitleaks detectando un secreto de prueba                                                    | [`2026-11-07_gitleaks_secreto-detectado.png`](../evidencia/seguridad/2026-11-07_gitleaks_secreto-detectado.png)                                                                                              |
| Semgrep antes (8 hallazgos)                                                                 | [`2026-11-07_semgrep_antes-8-hallazgos.txt`](../evidencia/seguridad/2026-11-07_semgrep_antes-8-hallazgos.txt)                                                                                                |
| Semgrep después (0 hallazgos)                                                               | [`2026-11-07_semgrep_despues-0-hallazgos.png`](../evidencia/seguridad/2026-11-07_semgrep_despues-0-hallazgos.png) <!-- el .txt está vacío: reemplazarlo con la salida de scripts/evidencia.sh o borrarlo --> |
| Trivy antes (dependencias e imágenes)                                                       | [`2026-11-08_trivy-fs_antes.txt`](../evidencia/seguridad/2026-11-08_trivy-fs_antes.txt) y [`2026-11-08_trivy-image_antes.txt`](../evidencia/seguridad/2026-11-08_trivy-image_antes.txt)                      |
| Resumen de Trivy por librería                                                               | [`trivy-resumen.md`](../evidencia/seguridad/trivy-resumen.md)                                                                                                                                                |
| Todos los controles en verde (Gitleaks, Semgrep, Trivy fs, Trivy de las 6 imágenes, Newman) | [`corridas/2026-12-01/`](../evidencia/corridas/2026-12-01/) (cómo leerla: [`corridas/README.md`](../evidencia/corridas/README.md))                                                                           |
| Aviso por mail de ECR con vulnerabilidades                                                  | [`2026-11-27_lambda_mail-ecr.png`](../evidencia/infra/monitoreo/2026-11-27_lambda_mail-ecr.png)                                                                                                              |

Los resultados se pueden reproducir en cualquier momento con `./scripts/evidencia.sh`, que corre las mismas herramientas y versiones que el CI y guarda la salida en `docs/evidencia/corridas/<fecha>/`.

### Los gates bloquean

Para cada control se abrió un PR que rompe algo a propósito. El CI quedó en rojo, GitHub no permitió el merge y el PR se cerró sin mergear.

| Prueba                                                                      | Job que falla                                             | PR           | Captura                                                                                                                                                                                                    |
| --------------------------------------------------------------------------- | --------------------------------------------------------- | ------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Archivo con un secreto de prueba                                            | Secretos (Gitleaks)                                       | Rama del #37 | [`2026-11-07_gitleaks_secreto-detectado.png`](../evidencia/seguridad/2026-11-07_gitleaks_secreto-detectado.png)                                                                                            |
| `urllib3==1.26.4` (HIGH con arreglo) agregado a `requirements.txt` de carts | SCA dependencias (Trivy) y Scan de seguridad cart (Trivy) | #68          | [`2026-12-01_github_pr-bloqueado-trivy.png`](../evidencia/seguridad/2026-12-01_github_pr-bloqueado-trivy.png), [`2026-12-01_trivy_gate-falla.png`](../evidencia/seguridad/2026-12-01_trivy_gate-falla.png) |
| Aserción de Newman alterada (el catálogo espera 500 en lugar de 200)        | Tests de integración (Newman)                             | #69          | [`2026-12-01_github_pr-bloqueado-newman.png`](../evidencia/testing/2026-12-01_github_pr-bloqueado-newman.png), [`2026-12-01_newman_gate-falla.png`](../evidencia/testing/2026-12-01_newman_gate-falla.png) |
| Push directo a `main`, sin PR                                               | Ruleset `proteger-main`                                   | —            | [`2026-12-01_terminal_push-directo-main-rechazado.png`](../evidencia/git/2026-12-01_terminal_push-directo-main-rechazado.png)                                                                              |

El ruleset `proteger-main` exige PR con aprobación, exige que todos los checks del CI estén en verde, bloquea los force push y no permite borrar la rama ([`2026-12-01_github_reglas-main.png`](../evidencia/git/2026-12-01_github_reglas-main.png)).

![Gitleaks detectando un secreto de prueba](../evidencia/seguridad/2026-11-07_gitleaks_secreto-detectado.png)

![Semgrep sin hallazgos](../evidencia/seguridad/2026-11-07_semgrep_despues-0-hallazgos.png)

![Aviso por mail de vulnerabilidades en ECR](../evidencia/infra/monitoreo/2026-11-27_lambda_mail-ecr.png)
