#!/usr/bin/env bash
# ------------------------------------------------------------------
# Corre todos los controles de calidad y seguridad en local y guarda
# cada resultado como evidencia, con la fecha del día.
#
# Corre lo mismo que el CI (mismas herramientas y versiones):
#   1. Gitleaks      secretos en el código
#   2. Semgrep       código inseguro (SAST)
#   3. Trivy fs      dependencias vulnerables (SCA)
#   4. Build         construye las 6 imágenes y anota su tamaño
#   5. Trivy image   vulnerabilidades de cada imagen
#   6. Newman        pruebas de integración contra la app levantada
#
# Uso (desde la raíz del repo, con Docker andando):
#   ./scripts/evidencia.sh
#
# Resultado: docs/evidencia/corridas/AAAA-MM-DD/
#   01_gitleaks.txt, 02_semgrep.txt, ... y RESUMEN.txt
#
# El script NO se detiene si un control falla: sigue con el resto y al
# final muestra un resumen con OK / FALLA de cada uno.
# Mientras corre, todo se ve en la terminal: ahí se sacan las capturas.
# ------------------------------------------------------------------
set -uo pipefail

FECHA="$(date +%F)"
SALIDA="docs/evidencia/corridas/$FECHA"

GITLEAKS_IMG="zricethezav/gitleaks:v8.21.2"
SEMGREP_IMG="semgrep/semgrep:1.95.0"
TRIVY_IMG="aquasec/trivy:0.57.0"
NEWMAN_IMG="postman/newman:6.1.3-alpine"

# Colores para la terminal (no se guardan en los .txt)
VERDE='\033[0;32m'; ROJO='\033[0;31m'; AZUL='\033[1;34m'; NC='\033[0m'

declare -a RESULTADOS=()

# ---- Funciones auxiliares ------------------------------------------

titulo() {
  echo
  echo -e "${AZUL}=================================================================${NC}"
  echo -e "${AZUL}  $1${NC}"
  echo -e "${AZUL}=================================================================${NC}"
}

# Saca los códigos de color de la salida antes de guardarla en el archivo
sin_colores() {
  sed -r 's/\x1B\[[0-9;]*[A-Za-z]//g'
}

# Ejecuta un comando, lo muestra en pantalla y lo guarda en un archivo.
#   correr <nombre> <archivo> <comando...>
correr() {
  local nombre="$1" archivo="$2"; shift 2
  {
    echo "# $nombre"
    echo "# Fecha: $(date '+%F %T')"
    echo "# Commit: $(git rev-parse --short HEAD 2>/dev/null || echo 'sin git')"
    echo "# Comando: $*"
    echo
  } > "$SALIDA/$archivo"

  "$@" 2>&1 | tee >(sin_colores >> "$SALIDA/$archivo")
  local codigo=${PIPESTATUS[0]}

  if [ "$codigo" -eq 0 ]; then
    echo -e "${VERDE}✔ $nombre: OK${NC}"
    RESULTADOS+=("OK     $nombre")
  else
    echo -e "${ROJO}✘ $nombre: FALLA (código $codigo)${NC}"
    RESULTADOS+=("FALLA  $nombre  (ver $archivo)")
  fi
}

# ---- Chequeos previos ----------------------------------------------

if [ ! -f docker-compose.yml ]; then
  echo "Corré el script desde la raíz del repo: ./scripts/evidencia.sh"
  exit 1
fi
if ! docker info > /dev/null 2>&1; then
  echo "Docker no está andando. Abrí Docker Desktop (o iniciá el servicio) y probá de nuevo."
  exit 1
fi

mkdir -p "$SALIDA"
echo "Guardando la evidencia en: $SALIDA"

# Copia limpia del repo: SOLO los archivos commiteados, igual que el
# checkout que hace el CI. Así Gitleaks y Trivy no revisan archivos
# locales que nunca se suben (.env, node_modules, .terraform...).
# Ojo: los cambios sin commitear no se revisan.
LIMPIO="$PWD/.evidencia-repo-limpio"
rm -rf "$LIMPIO" && mkdir -p "$LIMPIO"
trap 'rm -rf "$LIMPIO"' EXIT
if git rev-parse --git-dir > /dev/null 2>&1; then
  git archive HEAD | tar -x -C "$LIMPIO"
  echo "Gitleaks y Trivy revisan el commit $(git rev-parse --short HEAD) (solo archivos commiteados)."
  if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "Aviso: hay cambios sin commitear; no entran en esta revisión."
  fi
else
  echo "Aviso: no es un repo git; se revisa la carpeta completa (puede incluir .env)."
  LIMPIO="$PWD"
fi

# ---- 1. Gitleaks ---------------------------------------------------
titulo "1/6  Gitleaks: secretos en el código"
correr "Gitleaks" "01_gitleaks.txt" \
  docker run --rm -v "$LIMPIO":/repo "$GITLEAKS_IMG" \
    dir /repo -v --redact --config /repo/.gitleaks.toml

# ---- 2. Semgrep ----------------------------------------------------
titulo "2/6  Semgrep: código inseguro (SAST)"
correr "Semgrep" "02_semgrep.txt" \
  docker run --rm -v "$PWD":/src "$SEMGREP_IMG" \
    semgrep scan --config p/default --metrics=off --error --severity ERROR

# ---- 3. Trivy fs ---------------------------------------------------
titulo "3/6  Trivy: dependencias vulnerables (SCA)"
correr "Trivy dependencias" "03_trivy-fs.txt" \
  docker run --rm -v "$LIMPIO":/src -v trivy-cache:/root/.cache/ "$TRIVY_IMG" fs \
    --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 /src

# ---- 4. Build y tamaño de las imágenes -----------------------------
titulo "4/6  Construcción de las imágenes"

# .env para docker compose: si no existe, se crea con contraseñas al azar
# (igual que en el CI). Si ya existe, no se toca.
if [ ! -f .env ]; then
  echo "No hay .env: se crea uno con contraseñas aleatorias (no se sube al repo)."
  {
    echo "POSTGRES_USER=retail_user"
    echo "POSTGRES_PASSWORD=$(openssl rand -hex 16)"
    echo "ADMIN_USERNAME=admin"
    echo "ADMIN_PASSWORD=$(openssl rand -hex 16)"
    echo "ADMIN_JWT_SECRET=$(openssl rand -hex 32)"
  } > .env
fi

correr "Build de imágenes" "04_build.txt" docker compose build

# Imágenes propias de Tero (las de compose, sin postgres ni redis)
IMAGENES=$(docker compose config --images | grep -vE '^(postgres|redis)')

echo
echo "Tamaño de las imágenes:"
{
  echo "# Tamaño de las imágenes - $(date '+%F %T')"
  echo
  printf "%-45s %s\n" "IMAGEN" "TAMAÑO"
  for img in $IMAGENES; do
    printf "%-45s %s\n" "$img" "$(docker image inspect "$img" --format '{{.Size}}' \
      | awk '{printf "%.1f MB", $1/1000/1000}')"
  done
} | tee "$SALIDA/04_tamano-imagenes.txt"

# ---- 5. Trivy image ------------------------------------------------
titulo "5/6  Trivy: vulnerabilidades de cada imagen"
for img in $IMAGENES; do
  servicio="${img##*-}"   # devops-tero-2026-catalog -> catalog
  echo
  echo "--- Imagen: $img"
  correr "Trivy imagen $servicio" "05_trivy-image_${servicio}.txt" \
    docker run --rm \
      -v /var/run/docker.sock:/var/run/docker.sock \
      -v "$PWD":/src -v trivy-cache:/root/.cache/ "$TRIVY_IMG" image \
      --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 \
      --ignorefile /src/.trivyignore "$img"
done

# ---- 6. Newman -----------------------------------------------------
titulo "6/6  Newman: pruebas de integración"

echo "Levantando la aplicación (puede tardar 1 o 2 minutos)..."
docker compose up -d --wait --wait-timeout 180

echo "Esperando a que la tienda responda..."
for i in $(seq 1 30); do
  if curl -sf http://localhost:8080/api/catalog/products > /dev/null; then
    echo "La aplicación responde."; break
  fi
  sleep 2
done

# Docker Engine en Linux: el contenedor de Newman usa la red del equipo.
# Docker Desktop (Mac, Windows y también Linux) corre los contenedores en
# una máquina virtual: ahí se llega a la tienda por host.docker.internal.
if [ "$(uname -s)" = "Linux" ] && ! docker context show 2>/dev/null | grep -q desktop; then
  RED="--network host"; BASE_URL="http://localhost:8080"
else
  RED=""; BASE_URL="http://host.docker.internal:8080"
fi
echo "Newman va a probar contra: $BASE_URL"

mkdir -p "$SALIDA/newman"
# shellcheck disable=SC2086
correr "Newman" "06_newman.txt" \
  docker run --rm $RED \
    -v "$PWD/tests/integration":/etc/newman \
    -v "$PWD/$SALIDA/newman":/etc/newman/resultados \
    "$NEWMAN_IMG" run tero.postman_collection.json \
    --env-var baseUrl="$BASE_URL" \
    --reporters cli,junit \
    --reporter-junit-export /etc/newman/resultados/newman.xml

echo
echo "La aplicación sigue levantada en http://localhost:8080 (tienda) y"
echo "http://localhost:8081 (admin). Para apagarla: docker compose down"

# ---- Resumen -------------------------------------------------------
titulo "RESUMEN"
{
  echo "Corrida del $(date '+%F %T') - commit $(git rev-parse --short HEAD 2>/dev/null || echo 'sin git')"
  echo
  for r in "${RESULTADOS[@]}"; do echo "$r"; done
} | tee "$SALIDA/RESUMEN.txt"

echo
echo "Evidencia guardada en: $SALIDA"
