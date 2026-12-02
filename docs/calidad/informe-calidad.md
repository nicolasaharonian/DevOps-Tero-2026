# Informe de calidad y testing

Este informe cubre la sección 4 de la letra: qué pruebas automatizadas se implementaron, cómo se analiza la calidad del código, qué umbrales funcionan como quality gate y qué se concluye de los resultados. La parte de seguridad (sección 5) está en [`docs/seguridad/informe-seguridad.md`](../seguridad/informe-seguridad.md).

**Estado al 01/12/2026:** cada PR corre pruebas de integración del flujo de compra completo y un análisis de SonarCloud con quality gate; si cualquiera de los dos falla, el PR no se puede mergear. Las mismas pruebas vuelven a correr en el CD contra dev y test, y frenan la promoción al siguiente ambiente si fallan.

## 1. Controles de calidad en el pipeline

| Control | Herramienta | Qué verifica | Cuándo | Bloquea si |
|---|---|---|---|---|
| Pruebas de integración | Postman/Newman 6.1.3 | El flujo de compra de punta a punta, pasando por los 5 servicios de la tienda | Cada PR (contra la app levantada con `docker compose`) y en el CD después de desplegar en dev y en test (contra el ALB de cada ambiente) | Falla una sola aserción |
| Prueba de humo | `curl` + `jq` | Que la tienda responda y el catálogo tenga al menos un producto | En el CD, después de desplegar en prod | La tienda no responde o el catálogo está vacío |
| Análisis estático de calidad | SonarCloud | Bugs, code smells, duplicación y security hotspots de los 6 servicios (Go, TypeScript, Python) | Cada PR y cada merge a `main` | El quality gate da "Failed" |

Newman y SonarCloud son status checks obligatorios en el ruleset de `main`. En el CD, Newman funciona como quality gate entre ambientes: si falla en dev, la versión no llega a test; si falla en test, no llega a prod.

## 2. Pruebas de integración (Newman)

La colección [`tests/integration/tero.postman_collection.json`](../../tests/integration/tero.postman_collection.json) recorre una compra completa como lo haría un cliente. Cada request usa datos del anterior (el id del producto, el del cliente), así que si un servicio falla, la cadena se corta ahí.

| # | Paso | Request | Servicio que lo resuelve | Aserciones |
|---|---|---|---|---|
| 1 | Ver el catálogo | `GET /api/catalog/products` | catalog | 3: responde 200, devuelve al menos un producto, cada producto tiene id, nombre y precio |
| 2 | Agregar al carrito | `POST /api/carts/{cliente}/items` | carts | 2 |
| 3 | Ver el carrito | `GET /api/carts/{cliente}` | carts | 2 |
| 4 | Preparar la compra | `POST /api/checkout/{cliente}/update` | checkout | 2 |
| 5 | Confirmar la compra | `POST /api/checkout/{cliente}/submit` | checkout → orders | 2 |
| 6 | Verificar la orden | `GET /api/orders` | orders | 2 |
| | | | **Total** | **13** |

**Por qué pruebas de integración:** el código heredado no tiene tests unitarios, y los problemas que más le importan a Tero no están dentro de un servicio sino entre ellos (variables de entorno, nombres de host, contraseñas, rutas). Una prueba del flujo completo detecta en un solo paso que la tienda dejó de vender, que es lo que el negocio necesita saber.

**Cómo corre:** todos los requests entran por la UI (`/api/*`), igual que un navegador. Por eso la misma colección sirve en cualquier lugar cambiando solo `baseUrl`:

| Dónde | Contra qué | Para qué |
|---|---|---|
| CI (cada PR) | La app levantada con `docker compose` (6 servicios + Postgres + Redis, contraseñas aleatorias generadas en el momento) en `http://localhost:8080` | Que ningún cambio que rompa la compra llegue a `main` |
| CD, ambiente dev | El ALB público de dev (`terraform output app_url`) | Gate para promover a test |
| CD, ambiente test | El ALB público de test | Gate para promover a prod |
| CD, ambiente prod | Prueba de humo de solo lectura, no la colección | La colección crearía carritos y órdenes falsas en la tienda real |

Antes de las pruebas, el CD también verifica que los 6 servicios corran exactamente la versión desplegada. Si el circuit breaker de ECS hizo rollback, los servicios quedan estables pero con la versión vieja: ese paso lo detecta y falla.

**Resultado actual:** 13 de 13 aserciones pasan. El reporte JUnit de cada corrida (`newman.xml` en el CI, `newman-<ambiente>.xml` en el CD) queda descargable en la pestaña Actions de GitHub.

## 3. Análisis estático (SonarCloud)

### Quality gate

Se usa el quality gate **Sonar way**, aplicado sobre el **código nuevo** de cada PR (`sonar.qualitygate.wait=true`: si el gate falla, falla el job del CI):

| Condición | Umbral |
|---|---|
| Reliability rating (bugs) | A |
| Security rating (vulnerabilidades) | A |
| Maintainability rating (code smells) | A |
| Duplicación en código nuevo | ≤ 3% |
| Security hotspots revisados | 100% |
| Coverage en código nuevo | No aplica (ver abajo) |

**Por qué sobre código nuevo y no sobre todo el código:** el código heredado de Tero tiene deuda acumulada. Exigir que todo el proyecto cumpla los umbrales bloquearía cualquier PR hasta arreglar código que nadie tocó. Aplicarlo al código nuevo ("clean as you code") permite seguir trabajando y garantiza que la deuda no crezca: cada línea que se agrega o modifica tiene que cumplir.

**Por qué no se exige coverage:** los servicios no tienen tests unitarios, así que no hay reporte de coverage para importar. Con la condición activa, SonarCloud vería 0% y bloquearía todos los PRs. Se excluyó de la métrica (`sonar.coverage.exclusions=**/*` en `sonar-project.properties`) y la verificación funcional quedó a cargo de Newman (sección 2).

### Resultados

Página *Summary* de SonarCloud, pestaña *Overall Code*, rama `main`, commit `cde385f` (01/12/2026):

| Calidad | Issues abiertos | Rating |
|---|---|---|
| Security (vulnerabilidades) | 11 (5 Medium, 6 Low aprox.) | C |
| Reliability (bugs) | 6 | C |
| Maintainability (code smells) | 24 | A |

| Métrica | Valor |
|---|---|
| Quality gate | **Passed** (todas las condiciones) |
| Líneas de código | 2.200 |
| Duplicación | 0,0 % (sobre 2.800 líneas) |
| Security hotspots | 0 |
| Issues aceptados sin corregir | 0 |
| Coverage | Sin datos (excluido a propósito, ver arriba) |

Captura: [`2026-12-01_sonarcloud_panel.png`](../evidencia/calidad/2026-12-01_sonarcloud_panel.png).

Un mismo issue puede afectar más de una calidad (por ejemplo, seguridad y confiabilidad), por eso el total de la vista general (36) es menor que la suma de las tres categorías (41).

**Hallazgos de seguridad y confiabilidad:** <!-- COMPLETAR: con la lista de Analysis → Issues filtrada por Security y por Reliability: qué regla es cada uno, en qué servicio, y si se corrige, es falso positivo o queda como deuda -->

## 4. Interpretación de los resultados

Las pruebas de integración pasan en todas las corridas: el flujo de compra funciona de punta a punta, y cualquier cambio que lo rompa queda frenado antes de llegar a `main`. Es la garantía más importante para Tero, porque cubre la interacción entre servicios, que es donde se concentraron los problemas al llevar la app a AWS (rutas del ALB interno, contraseñas con caracteres especiales).

SonarCloud muestra un código heredado con buena mantenibilidad (rating A, sin duplicación) pero con deuda en seguridad y confiabilidad: 11 issues de seguridad y 6 de confiabilidad, ambos con rating C, todos de severidad media o baja. Ninguno lo introdujo el equipo durante la consultoría: estaban en el código original, y el gate, que se aplica al código nuevo, impide que se sumen otros. Que no haya issues "aceptados" significa que ninguno se marcó como falso positivo para esconderlo: quedan visibles para corregirlos.

La principal limitación es la falta de tests unitarios: hoy no se puede medir coverage, y un error dentro de la lógica de un servicio que no afecte el flujo de compra (por ejemplo, el cálculo de un descuento) no lo detecta nadie.

## 5. Recomendaciones

1. **Corregir los 11 issues de seguridad y los 6 de confiabilidad** del código heredado, para llevar ambos ratings de C a A. Son de severidad media o baja y están identificados en SonarCloud.
2. **Tests unitarios** en checkout y orders, los servicios del flujo de compra, para poder activar la condición de coverage (por ejemplo, ≥ 60% en código nuevo).
3. **Más casos en Newman:** errores esperados (producto inexistente, carrito vacío) y el panel de admin, no solo el camino feliz.
4. **Pruebas de carga** con k6 sobre el catálogo y el checkout, para conocer cuántos pedidos por segundo aguanta la configuración mínima de Fargate.
5. **Bajar la deuda de a poco:** cada PR que toque un archivo arregla los code smells de ese archivo.

## 6. Evidencia

| Qué | Archivo |
|---|---|
| Newman pasando en el CI | [`2026-11-15_newman_ci-verde.png`](../evidencia/testing/2026-11-15_newman_ci-verde.png) |
| Reporte JUnit de Newman | [`2026-11-15_newman_reporte-junit.xml`](../evidencia/testing/2026-11-15_newman_reporte-junit.xml) |
| Newman en el CD contra dev y test | <!-- COMPLETAR: captura de la corrida del CD (pasos "Pruebas de integración (Newman)") --> |
| Newman en local | [`corridas/2026-12-01/06_newman.txt`](../evidencia/corridas/2026-12-01/06_newman.txt) |
| PR bloqueado por Newman (#69) | [`2026-12-01_github_pr-bloqueado-newman.png`](../evidencia/testing/2026-12-01_github_pr-bloqueado-newman.png) y [`2026-12-01_newman_gate-falla.png`](../evidencia/testing/2026-12-01_newman_gate-falla.png) |
| Panel de SonarCloud (Summary, Overall Code) | [`2026-12-01_sonarcloud_panel.png`](../evidencia/calidad/2026-12-01_sonarcloud_panel.png) |
| Condiciones del quality gate | <!-- COMPLETAR: docs/evidencia/calidad/2026-12-01_sonarcloud_quality-gate.png --> |

![Newman pasando en el CI](../evidencia/testing/2026-11-15_newman_ci-verde.png)
