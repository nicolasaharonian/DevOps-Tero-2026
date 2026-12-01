# Optimización de imágenes Docker: servicios Go (catalog y orders)

Issue relacionado: #5 · PR: #31 · Rama: `feature/5-docker-go`

## 1. Contexto

En la revisión preliminar, el auditor observó que:

> Todas las imágenes de contenedor se construyen en un solo paso sobre imágenes base completas, y los procesos corren como administrador (root) dentro del contenedor.

Este documento describe cómo se resolvió esa observación en los servicios escritos en Go: catalog y orders.

## 2. Situación inicial

Dockerfile original (igual en ambos servicios, cambiando el nombre del binario):

```dockerfile
FROM golang:1.24
WORKDIR /app
COPY . .
RUN go mod download
RUN go build -o orders .
EXPOSE 8080
CMD ["./orders"]
```

### Problemas detectados

| Problema | Impacto |
|---|---|
| Imagen base completa (`golang:1.24`, basada en Debian) | La imagen final incluye el compilador de Go, git, gcc y cientos de paquetes del sistema que no se usan en ejecución. Más tamaño y más vulnerabilidades potenciales |
| Un solo stage | El código fuente y las herramientas de compilación quedan dentro de la imagen que se despliega |
| Sin instrucción `USER` | El proceso corre como root dentro del contenedor. Si alguien explota una vulnerabilidad de la app, obtiene privilegios de administrador en el contenedor |
| Sin `.dockerignore` | `COPY . .` copia todo el directorio, incluso archivos innecesarios o sensibles (`.git`, `.env`, binarios locales) |
| `COPY . .` antes de `go mod download` | Cualquier cambio en el código invalida la caché y obliga a descargar todas las dependencias en cada build |

### Medición inicial

Comandos usados:

```bash
docker images | grep -E "catalog|orders"
docker compose run --rm --entrypoint whoami orders
docker compose run --rm --entrypoint whoami catalog
```

| Servicio | Uso en disco | Tamaño de imagen | Usuario |
|---|---|---|---|
| catalog | 2,26 GB | 570 MB | root |
| orders | 2,03 GB | 499 MB | root |

Captura: `docs/evidencia/docker-go-antes.png` <!-- COMPLETAR: subir la captura al repo -->

## 3. Solución aplicada

### 3.1 Construcción multi-stage

El Dockerfile se divide en dos etapas:

- **build:** imagen con Go, usada solo para compilar el binario.
- **runtime:** imagen mínima que recibe únicamente el binario compilado.

Todo lo que se usa para compilar (compilador, código fuente, caché de módulos) queda en la primera etapa y no llega a la imagen final.

### 3.2 Dockerfile resultante (orders)

```dockerfile
# ---------- Etapa 1: compilación ----------
FROM golang:1.27-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -o /out/orders .

# ---------- Etapa 2: ejecución (imagen mínima, sin root) ----------
FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/orders /orders
USER nonroot:nonroot
EXPOSE 8080
ENTRYPOINT ["/orders"]
```

Para catalog el archivo es el mismo, reemplazando `orders` por `catalog`.

> **Nota de versión:** en el #31 la etapa de compilación usaba `golang:1.24-alpine`. En el #41 se actualizó a `golang:1.27-alpine` porque Trivy detectó 23 vulnerabilidades HIGH en la librería estándar de Go 1.24 (ver el informe de seguridad). Como la imagen final solo lleva el binario, el cambio de versión no afecta el tamaño ni el usuario.

### 3.3 Explicación de cada decisión

| Instrucción | Por qué |
|---|---|
| `golang:1.27-alpine AS build` | Imagen de compilación más liviana. `AS build` le da nombre a la etapa para referenciarla después |
| `COPY go.mod go.sum` + `go mod download` antes del `COPY . .` | Docker cachea la capa de dependencias. Si cambia el código pero no las dependencias, no se vuelven a descargar y el build es mucho más rápido |
| `CGO_ENABLED=0` | Genera un binario estático, sin dependencias de librerías C del sistema. Es lo que permite ejecutarlo en una imagen sin sistema operativo completo |
| `distroless/static-debian12:nonroot` | Imagen mínima (~2 MB) sin shell, sin gestor de paquetes y sin utilidades. Reduce al mínimo la superficie de ataque. La variante `nonroot` trae un usuario sin privilegios |
| `COPY --from=build` | Copia solo el binario desde la etapa de compilación |
| `USER nonroot:nonroot` | El proceso no corre como root |
| `ENTRYPOINT ["/orders"]` | Forma exec: el binario es el proceso principal (PID 1) y recibe directamente las señales de apagado del orquestador |

### 3.4 `.dockerignore`

Creado en `src/orders/` y `src/catalog/`:

```
.git
.env
*.md
Dockerfile
.dockerignore
orders        # en src/catalog/: catalog (binario compilado localmente)
```

Evita que entren al contexto de build archivos innecesarios o sensibles, y acelera el envío del contexto al daemon de Docker.

## 4. Verificación

### 4.1 Funcionamiento

```bash
docker compose build catalog orders
docker compose up -d
docker compose ps                      # catalog y orders en estado "running"
docker compose logs catalog orders     # sin errores
```

Prueba funcional en `http://localhost:8080`:

- La tienda muestra los productos (catalog funciona).
- Se completa una compra y se crea la orden (orders funciona).

Además, la colección de Newman (`tests/integration/tero.postman_collection.json`) verifica ese mismo flujo en cada PR y en cada despliegue a dev y test.

### 4.2 Medición final

```bash
docker images | grep -E "catalog|orders"
docker inspect --format '{{.Config.User}}' devops-tero-2026-orders
docker inspect --format '{{.Config.User}}' devops-tero-2026-catalog
```

Las imágenes distroless no tienen shell ni el comando `whoami`, por eso el usuario se verifica con `docker inspect`. Que no se pueda abrir una shell dentro del contenedor es parte de la mejora de seguridad.

Resultado (medido el 01/12/2026):

```
devops-tero-2026-catalog:latest   3ab822da2d27   59.7MB   18.6MB
devops-tero-2026-orders:latest    7d51ce914b30   50.1MB   15.4MB
nonroot:nonroot
nonroot:nonroot
```

| Servicio | Uso en disco (antes → después) | Tamaño de imagen (antes → después) | Reducción | Usuario |
|---|---|---|---|---|
| catalog | 2,26 GB → 59,7 MB | 570 MB → 18,6 MB | 97 % | root → nonroot |
| orders | 2,03 GB → 50,1 MB | 499 MB → 15,4 MB | 97 % | root → nonroot |

Las imágenes finales son unas 30 veces más chicas: pasan de cientos de MB a menos de 20 MB, porque solo contienen el binario compilado sobre una base distroless. Además de ocupar menos, se descargan más rápido en cada despliegue en ECS y tienen muchos menos paquetes que puedan tener vulnerabilidades.

Captura: `docs/evidencia/docker-go-despues.png` <!-- COMPLETAR: subir la captura al repo -->

## 5. Consideraciones y limitaciones

- **SQLite en catalog:** el `go.mod` de catalog incluye un driver de SQLite (`gorm.io/driver/sqlite`, que usa `go-sqlite3`) que requiere CGO. Al compilar con `CGO_ENABLED=0`, ese proveedor de persistencia no está disponible en la imagen. Se acepta porque en todos los ambientes (local y nube) catalog usa PostgreSQL.
- **Debugging:** al no tener shell, no se puede hacer `docker exec ... sh` en estos contenedores. Para diagnosticar se usan los logs (`docker compose logs` en local y CloudWatch en la nube). Si alguna vez fuera imprescindible, existe la variante `distroless/static-debian12:debug-nonroot`, que incluye una shell mínima; no se usa en producción.
- **Versión de Go:** el `go.mod` de ambos servicios pide `go 1.26.0`; la imagen `golang:1.27-alpine` lo cumple.
- **Imagen base Debian 12:** `static-debian12` no tiene paquetes del sistema con vulnerabilidades conocidas (Trivy reporta 0), porque solo trae lo mínimo para ejecutar un binario estático: certificados, zona horaria y el usuario `nonroot`.

## 6. Resultado

Observación del auditor resuelta para catalog y orders:

- ✅ Construcción multi-stage
- ✅ Imagen base mínima (distroless)
- ✅ Proceso como usuario no-root
- ✅ `.dockerignore` adecuado
- ✅ Funcionamiento verificado con `docker compose` y con las pruebas de Newman
- ✅ 0 vulnerabilidades HIGH/CRITICAL en ambas imágenes (Trivy, corrida del 01/12/2026)
