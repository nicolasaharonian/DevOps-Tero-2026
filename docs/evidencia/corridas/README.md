# Evidencia de los controles: cómo leer cada archivo

Cada carpeta de este directorio es una corrida de `scripts/evidencia.sh`, que ejecuta en local los mismos controles de seguridad y calidad que el CI, con las mismas herramientas y versiones. Hay un archivo por control, y cada uno responde a un requisito de la letra o a una observación del auditor.

Para generar una corrida nueva, desde la raíz del repo y con Docker andando:

```bash
./scripts/evidencia.sh
```

El resultado queda en `docs/evidencia/corridas/<fecha>/`. Gitleaks y Trivy de dependencias revisan solo los archivos commiteados, igual que el CI: los archivos locales (`.env`, `node_modules`) no entran, y los cambios sin commitear tampoco.

## Resumen

| Archivo | Herramienta | Qué revisa | Requisito | Resultado esperado |
|---|---|---|---|---|
| `01_gitleaks.txt` | Gitleaks | Secretos escritos en el código | 5.6, 5.7 | `no leaks found` |
| `02_semgrep.txt` | Semgrep | Código inseguro (SAST) | 5.4 | `0 findings` |
| `03_trivy-fs.txt` | Trivy `fs` | Vulnerabilidades en las dependencias (SCA) | 5.1, 5.2 | OK en el RESUMEN |
| `04_build.txt` | Docker Compose | Construcción de las 6 imágenes | 3.1 | 6 líneas `Built` |
| `04_tamano-imagenes.txt` | Docker | Peso de cada imagen | 3.1 | Tabla con los tamaños |
| `05_trivy-image_<servicio>.txt` | Trivy `image` | Vulnerabilidades de cada imagen | 5.3 | `Total: 0` |
| `06_newman.txt` y `newman/newman.xml` | Newman | Compra completa de punta a punta | 4.1 | `assertions 13, failed 0` |
| `RESUMEN.txt` | — | Estado de todos los controles | — | 11 líneas en OK |

Cada herramienta cubre un riesgo que las otras no ven: Gitleaks revisa lo que escribe el equipo (secretos), Semgrep revisa cómo lo escribe (código inseguro), Trivy revisa lo que se usa de terceros (librerías e imágenes) y Newman revisa que todo junto funcione.

## Detalle por archivo

### `01_gitleaks.txt`: secretos en el código

- **Qué es:** busca contraseñas, tokens y claves escritas en los archivos del repositorio.
- **Por qué se usa:** la primera observación del auditor fue que había contraseñas en el repositorio, y la letra exige un detector de secretos que falle el build (5.6 y 5.7). Una vez que una contraseña llega a GitHub, cualquiera con acceso al repositorio la puede usar.
- **Qué mirar:** la línea `no leaks found`. Si encuentra algo, muestra el archivo, la línea y la regla que lo detectó, con el valor oculto (`REDACTED`).

### `02_semgrep.txt`: código inseguro (SAST)

- **Qué es:** lee el código sin ejecutarlo y busca patrones peligrosos, como consultas SQL armadas con texto del usuario, configuraciones inseguras o acciones de GitHub sin fijar.
- **Por qué se usa:** la letra pide una herramienta de SAST (5.4). Se eligió Semgrep porque es gratuita y entiende los tres lenguajes de Tero (Go, TypeScript y Python), además de Dockerfiles, YAML y Terraform.
- **Qué mirar:** la línea `Ran N rules on N files: 0 findings`. Los avisos de archivos salteados (muy grandes o ignorados) son normales.

### `03_trivy-fs.txt`: dependencias vulnerables (SCA)

- **Qué es:** lee los archivos de dependencias (`go.mod`, `yarn.lock`, `package-lock.json`, `requirements.txt`) y compara cada librería contra una base de vulnerabilidades conocidas (CVE).
- **Por qué se usa:** la letra pide análisis de composición de software y un gate que bloquee ante vulnerabilidades HIGH o CRITICAL (5.1 y 5.2). La mayor parte del código que corre en Tero no lo escribió Tero: son librerías de terceros, y todos los días se publican fallas nuevas en librerías existentes.
- **Qué mirar:** el OK en `RESUMEN.txt`. Cuando no hay vulnerabilidades, Trivy no muestra ninguna tabla, solo las líneas de `INFO`. Si encuentra algo, muestra una tabla por archivo de dependencias.

### `04_build.txt`: construcción de las imágenes

- **Qué es:** el log de `docker compose build`, que construye las 6 imágenes.
- **Por qué se usa:** no es un control en sí, sino el paso previo para escanear las imágenes. Igual sirve como evidencia de las buenas prácticas de contenedores (3.1): se ven las etapas del build multi-stage (`build` → `stage-1`), las imágenes base mínimas (distroless y slim) y la carga del `.dockerignore` de cada servicio. Las líneas `CACHED` indican partes reutilizadas de un build anterior.
- **Qué mirar:** las 6 líneas `Image devops-tero-2026-<servicio> Built` al final.

### `04_tamano-imagenes.txt`: peso de cada imagen

- **Qué es:** cuántos MB pesa cada imagen.
- **Por qué se usa:** muestra el efecto de optimizar las imágenes (3.1), que fue otra observación del auditor. Una imagen más chica tiene menos paquetes (menos vulnerabilidades posibles) y se descarga más rápido en cada despliegue. catalog y orders, escritos en Go, pesan 50 a 60 MB porque la imagen final solo lleva el binario compilado.
- **Qué mirar:** la tabla de tamaños. Para compararla con el "antes", hay que construir una versión anterior a la optimización de los Dockerfiles y medir de la misma forma.

### `05_trivy-image_<servicio>.txt`: vulnerabilidades de cada imagen

- **Qué es:** escanea la imagen ya construida: el sistema operativo base (paquetes de Debian como `zlib1g`) y las librerías que quedaron dentro de la imagen. Hay un archivo por servicio.
- **Por qué se usa:** la letra pide escanear cada imagen antes de publicarla en el registro (5.3). Revisa algo que `trivy fs` no ve: los paquetes del sistema operativo de la imagen base, que no están en ningún archivo del repositorio. En el CD, si este paso falla, la imagen no se publica en ECR y no se despliega.
- **Qué mirar:** `Total: 0 (HIGH: 0, CRITICAL: 0)`. Si aparece `Some vulnerabilities have been ignored/suppressed`, son las excepciones documentadas en `.trivyignore`, cada una con motivo y fecha de vencimiento.

Cómo leer una tabla de Trivy cuando encuentra algo:

| Columna | Significado |
|---|---|
| Library | Librería o paquete afectado |
| Vulnerability | Código de la falla (CVE) |
| Severity | Gravedad: CRITICAL, HIGH, MEDIUM, LOW |
| Installed Version | Versión que tiene la imagen o el proyecto |
| Fixed Version | Versión que corrige la falla. Si tiene valor, existe un arreglo y el gate bloquea |

### `06_newman.txt` y `newman/newman.xml`: pruebas de integración

- **Qué es:** levanta la tienda completa con `docker compose` y hace una compra de punta a punta: ver el catálogo, agregar al carrito, ver el carrito, preparar la compra, confirmarla y verificar que la orden quedó registrada. El `.xml` es el mismo resultado en formato JUnit, que leen las herramientas de CI.
- **Por qué se usa:** la letra pide pruebas funcionales o de integración entre microservicios (4.1). Es la única prueba que confirma que los servicios funcionan juntos: las demás herramientas revisan el código, pero no si la tienda vende.
- **Qué mirar:** en la tabla final, la fila `assertions` con `13` ejecutadas y `0` fallidas. Cada ✓ es una verificación que pasó.

### `RESUMEN.txt`: el estado de todo

- **Qué es:** una línea por control con OK o FALLA, más la fecha y el commit revisado.
- **Por qué se usa:** muestra de un vistazo el estado del sistema. El commit permite saber exactamente qué versión del código se revisó, lo que responde a la observación del auditor de que no se sabía qué versión estaba corriendo.
- **Qué mirar:** las 11 líneas en OK. Si alguna dice FALLA, el archivo indicado entre paréntesis explica el motivo.

## Si un control da FALLA

Una FALLA no es un error del script: es el control funcionando. Lo más común es que se haya publicado una vulnerabilidad nueva en una librería que ya se usaba. Los pasos son:

1. Abrir el archivo del control que falló y ver qué encontró.
2. Si existe una versión corregida (`Fixed Version`), actualizar la dependencia o la imagen base.
3. Si no se puede corregir todavía, registrar una excepción en `.trivyignore` con el motivo y una fecha de vencimiento (`exp:`), y documentarla en el informe de seguridad.
4. Commitear el cambio y volver a correr el script.

Nunca se desactiva un control para que pase: se corrige la causa o se registra la excepción con motivo y vencimiento.
