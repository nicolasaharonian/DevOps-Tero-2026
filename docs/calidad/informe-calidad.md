# Informe de calidad y testing

Este informe cubre la sección 4 de la letra: qué pruebas automatizadas se implementaron, cómo se analiza la calidad del código, qué umbrales funcionan como quality gate y qué se concluye de los resultados. La parte de seguridad (sección 5) está en [`docs/seguridad/informe-seguridad.md`](../seguridad/informe-seguridad.md).

**Estado al 01/12/2026:** cada PR corre pruebas de integración del flujo de compra completo y un análisis de SonarCloud con quality gate; si cualquiera de los dos falla, el PR no se puede mergear. Las mismas pruebas vuelven a correr en el CD contra dev y test, y frenan la promoción al siguiente ambiente si fallan.

## 1. Controles de calidad en el pipeline

| Control                      | Herramienta          | Qué verifica                                                                                   | Cuándo                                                                                                                                   | Bloquea si                                     |
| ---------------------------- | -------------------- | ---------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------- |
| Pruebas de integración       | Postman/Newman 6.1.3 | El flujo de compra de punta a punta, pasando por los 5 servicios de la tienda                  | Cada PR (contra la app levantada con `docker compose`) y en el CD después de desplegar en dev y en test (contra el ALB de cada ambiente) | Falla una sola aserción                        |
| Prueba de humo               | `curl` + `jq`        | Que la tienda responda y el catálogo tenga al menos un producto                                | En el CD, después de desplegar en prod                                                                                                   | La tienda no responde o el catálogo está vacío |
| Análisis estático de calidad | SonarCloud           | Bugs, code smells, duplicación y security hotspots de los 6 servicios (Go, TypeScript, Python) | Cada PR y cada merge a `main`                                                                                                            | El quality gate da "Failed"                    |

Newman y SonarCloud son status checks obligatorios en el ruleset de `main`. En el CD, Newman funciona como quality gate entre ambientes: si falla en dev, la versión no llega a test; si falla en test, no llega a prod.

## 2. Pruebas de integración (Newman)

La colección [`tests/integration/tero.postman_collection.json`](../../tests/integration/tero.postman_collection.json) recorre una compra completa como lo haría un cliente. Cada request usa datos del anterior (el id del producto, el del cliente), así que si un servicio falla, la cadena se corta ahí.

| #   | Paso                | Request                               | Servicio que lo resuelve | Aserciones                                                                              |
| --- | ------------------- | ------------------------------------- | ------------------------ | --------------------------------------------------------------------------------------- |
| 1   | Ver el catálogo     | `GET /api/catalog/products`           | catalog                  | 3: responde 200, devuelve al menos un producto, cada producto tiene id, nombre y precio |
| 2   | Agregar al carrito  | `POST /api/carts/{cliente}/items`     | carts                    | 2                                                                                       |
| 3   | Ver el carrito      | `GET /api/carts/{cliente}`            | carts                    | 2                                                                                       |
| 4   | Preparar la compra  | `POST /api/checkout/{cliente}/update` | checkout                 | 2                                                                                       |
| 5   | Confirmar la compra | `POST /api/checkout/{cliente}/submit` | checkout → orders        | 2                                                                                       |
| 6   | Verificar la orden  | `GET /api/orders`                     | orders                   | 2                                                                                       |
|     |                     |                                       | **Total**                | **13**                                                                                  |

**Por qué pruebas de integración:** el código heredado no tiene tests unitarios, y los problemas que más le importan a Tero no están dentro de un servicio sino entre ellos (variables de entorno, nombres de host, contraseñas, rutas). Una prueba del flujo completo detecta en un solo paso que la tienda dejó de vender, que es lo que el negocio necesita saber.

**Cómo corre:** todos los requests entran por la UI (`/api/*`), igual que un navegador. Por eso la misma colección sirve en cualquier lugar cambiando solo `baseUrl`:

| Dónde             | Contra qué                                                                                                                                        | Para qué                                                         |
| ----------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------- |
| CI (cada PR)      | La app levantada con `docker compose` (6 servicios + Postgres + Redis, contraseñas aleatorias generadas en el momento) en `http://localhost:8080` | Que ningún cambio que rompa la compra llegue a `main`            |
| CD, ambiente dev  | El ALB público de dev (`terraform output app_url`)                                                                                                | Gate para promover a test                                        |
| CD, ambiente test | El ALB público de test                                                                                                                            | Gate para promover a prod                                        |
| CD, ambiente prod | Prueba de humo de solo lectura, no la colección                                                                                                   | La colección crearía carritos y órdenes falsas en la tienda real |

Antes de las pruebas, el CD también verifica que los 6 servicios corran exactamente la versión desplegada. Si el circuit breaker de ECS hizo rollback, los servicios quedan estables pero con la versión vieja: ese paso lo detecta y falla.

**Resultado actual:** 13 de 13 aserciones pasan. El reporte JUnit de cada corrida (`newman.xml` en el CI, `newman-<ambiente>.xml` en el CD) queda descargable en la pestaña Actions de GitHub.

## 3. Análisis estático (SonarCloud)

### Quality gate

El proyecto usa el quality gate **Tero**, una copia del recomendado por SonarCloud (_Sonar way_) con sus mismas condiciones. Se aplica sobre el **código nuevo** de cada PR (`sonar.qualitygate.wait=true`: si el gate falla, falla el job del CI):

| Condición                            | Umbral                           |
| ------------------------------------ | -------------------------------- |
| Reliability rating (bugs)            | A                                |
| Security rating (vulnerabilidades)   | A                                |
| Maintainability rating (code smells) | A                                |
| Duplicación en código nuevo          | ≤ 3%                             |
| Security hotspots revisados          | 100%                             |
| Coverage en código nuevo             | ≥ 80 % (no se evalúa, ver abajo) |

**Por qué sobre código nuevo y no sobre todo el código:** el código heredado de Tero tiene deuda acumulada. Exigir que todo el proyecto cumpla los umbrales bloquearía cualquier PR hasta arreglar código que nadie tocó. Aplicarlo al código nuevo ("clean as you code") permite seguir trabajando y garantiza que la deuda no crezca: cada línea que se agrega o modifica tiene que cumplir.

**Por qué el coverage no bloquea:** la condición de 80 % está en el gate, pero no se evalúa. Los servicios heredados no tienen tests unitarios, así que no hay reporte de coverage: con la condición activa, SonarCloud vería 0 % y bloquearía todos los PRs. Por eso `sonar-project.properties` excluye todo el código del cálculo (`sonar.coverage.exclusions`), SonarCloud muestra "Sin datos" y la condición no se aplica. La verificación funcional la hace Newman (sección 2). Cuando se agreguen tests unitarios, alcanza con quitar esa exclusión para que el 80 % empiece a exigirse.

### Resultados

Página _Summary_ de SonarCloud, pestaña _Overall Code_, rama `main`, commit `cde385f` (01/12/2026):

| Calidad                       | Issues abiertos                   | Rating |
| ----------------------------- | --------------------------------- | ------ |
| Security (vulnerabilidades)   | 11 (5 de severidad media, 6 baja) | C      |
| Reliability (bugs)            | 6                                 | C      |
| Maintainability (code smells) | 24                                | A      |

| Métrica                       | Valor                                        |
| ----------------------------- | -------------------------------------------- |
| Quality gate                  | **Passed** (todas las condiciones)           |
| Líneas de código              | 2.200                                        |
| Duplicación                   | 0,0 % (sobre 2.800 líneas)                   |
| Security hotspots             | 0                                            |
| Issues aceptados sin corregir | 0                                            |
| Coverage                      | Sin datos (excluido a propósito, ver arriba) |

Captura: [`2026-12-01_sonarcloud_panel.png`](../evidencia/calidad/2026-12-01_sonarcloud_panel.png).

Un mismo issue puede afectar más de una calidad (por ejemplo, seguridad y confiabilidad), por eso el total de la vista general (36) es menor que la suma de las tres categorías (41).

**Hallazgos de seguridad (11):**

| Regla              | Dónde                                       | Cant. | Severidad | Qué significa                                                                                                                                 | Decisión                                                                                                                                                                                             |
| ------------------ | ------------------------------------------- | ----- | --------- | --------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `docker:S6505`     | Dockerfiles de ui, admin y checkout         | 3     | Media     | `npm ci` y `yarn install` ejecutan los scripts de instalación de las dependencias; un paquete malicioso podría correr código durante el build | Corregir: `npm ci --ignore-scripts` en ui y admin, `enableScripts: false` en el `.yarnrc.yml` de checkout                                                                                            |
| `docker:S8541`     | Dockerfile de carts                         | 1     | Media     | `pip install` sin `--only-binary :all:` puede ejecutar scripts de instalación de paquetes que vienen como código fuente                       | Corregir junto con el siguiente                                                                                                                                                                      |
| `docker:S8544`     | Dockerfile de carts                         | 1     | Media     | `requirements.txt` fija las versiones directas pero no las dependencias de las dependencias ni sus hashes                                     | Corregir: generar un `requirements.txt` con hashes (`pip-compile --generate-hashes`)                                                                                                                 |
| `typescript:S5332` | `src/ui/src/app.ts`                         | 4     | Baja      | Las direcciones por defecto de los servicios internos usan `http://`                                                                          | Riesgo aceptado: es tráfico interno de la VPC a través del ALB interno, que no tiene certificado (ver "Solo HTTP" en el informe de seguridad). En AWS las direcciones vienen de variables de entorno |
| `typescript:S5689` | `src/ui/src/app.ts`, `src/admin/src/app.ts` | 2     | Baja      | Express agrega el header `X-Powered-By`, que revela la tecnología del servidor                                                                | Corregir: `app.disable('x-powered-by')`, una línea por servicio                                                                                                                                      |

**Hallazgos de confiabilidad (6):**

| Regla              | Dónde                                               | Cant. | Severidad | Qué significa                                                        | Decisión                                                              |
| ------------------ | --------------------------------------------------- | ----- | --------- | -------------------------------------------------------------------- | --------------------------------------------------------------------- |
| `typescript:S7773` | `src/admin/src/app.ts` (2), `src/ui/src/app.ts` (1) | 3     | Media     | Usar `Number.parseInt` en lugar de `parseInt`                        | Deuda menor del código heredado: se corrige al tocar esos archivos    |
| `typescript:S9383` | `src/checkout/src/main.ts`                          | 1     | Media     | La llamada a `bootstrap()` no maneja el caso en que la promesa falle | Corregir: agregar `.catch` que registre el error y termine el proceso |
| `go:S8239`         | `src/catalog/main.go`                               | 1     | Media     | Crea un contexto nuevo en lugar de usar el que ya existe             | Deuda del código heredado                                             |
| `typescript:S7503` | `RedisCheckoutRepository.ts` (checkout)             | 1     | Baja      | Función `async` sin ningún `await`                                   | Deuda del código heredado                                             |

**De dónde vienen:** los 6 issues de confiabilidad y 6 de los de seguridad (los de `app.ts`) están en el código original de la aplicación. Los otros 5 de seguridad, los de severidad media, están en los Dockerfiles que reescribió el equipo (PRs #31, #33 y #34). Tres tienen la etiqueta `former-hotspot`: cuando el código entró eran _security hotspots_, que el gate pide revisar pero no corregir, y SonarCloud los reclasificó después como vulnerabilidades. Los dos de carts no tienen esa etiqueta; no está claro si son reglas agregadas después o si quedaron fuera del período de código nuevo. Son los primeros a corregir: cambios chicos en archivos del equipo.

## 4. Interpretación de los resultados

Las pruebas de integración pasan en todas las corridas: el flujo de compra funciona de punta a punta, y cualquier cambio que lo rompa queda frenado antes de llegar a `main`. Es la garantía más importante para Tero, porque cubre la interacción entre servicios, que es donde se concentraron los problemas al llevar la app a AWS (rutas del ALB interno, contraseñas con caracteres especiales).

SonarCloud muestra un código mantenible (rating A, sin duplicación) pero con deuda en seguridad y confiabilidad: 11 issues de seguridad y 6 de confiabilidad, ambos con rating C, todos de severidad media o baja. La mayoría estaba en el código original; los 5 de severidad media están en los Dockerfiles del equipo y aparecieron cuando SonarCloud reclasificó _security hotspots_ como vulnerabilidades o agregó reglas nuevas. Son también los más fáciles de corregir. Que no haya issues "aceptados" significa que ninguno se marcó como falso positivo para esconderlo: quedan visibles para corregirlos.

La principal limitación es la falta de tests unitarios: hoy no se puede medir coverage, y un error dentro de la lógica de un servicio que no afecte el flujo de compra (por ejemplo, el cálculo de un descuento) no lo detecta nadie.

## 5. Recomendaciones

1. **Corregir primero los 5 issues de seguridad de severidad media** de los Dockerfiles (`--ignore-scripts`, `enableScripts: false` y `requirements.txt` con hashes) y después el resto de la tabla de hallazgos, para llevar los ratings de seguridad y confiabilidad de C a A.
2. **Tests unitarios** en checkout y orders, los servicios del flujo de compra, para poder activar la condición de coverage (por ejemplo, ≥ 60% en código nuevo).
3. **Más casos en Newman:** errores esperados (producto inexistente, carrito vacío) y el panel de admin, no solo el camino feliz.
4. **Pruebas de carga** con k6 sobre el catálogo y el checkout, para conocer cuántos pedidos por segundo aguanta la configuración mínima de Fargate.
5. **Bajar la deuda de a poco:** cada PR que toque un archivo arregla los code smells de ese archivo.

## 6. Evidencia

| Qué                                                                            | Archivo                                                                                                                                                                                                     |
| ------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Newman pasando en el CI                                                        | [`2026-11-15_newman_ci-verde.png`](../evidencia/testing/2026-11-15_newman_ci-verde.png)                                                                                                                     |
| Reporte JUnit de Newman                                                        | [`2026-11-15_newman_reporte-junit.xml`](../evidencia/testing/2026-11-15_newman_reporte-junit.xml)                                                                                                           |
| Newman en el CD contra dev y test (CD #14: "Pruebas: completas" en dev y test) | [`2026124_cd-workflow-despliegue-aprobacion-produccion.webp.png`](../evidencia/cd/2026124_cd-workflow-despliegue-aprobacion-produccion.webp.png)                                                            |
| Newman en local                                                                | [`corridas/2026-12-01/06_newman.txt`](../evidencia/corridas/2026-12-01/06_newman.txt)                                                                                                                       |
| PR bloqueado por Newman (#69)                                                  | [`2026-12-01_github_pr-bloqueado-newman.png`](../evidencia/testing/2026-12-01_github_pr-bloqueado-newman.png) y [`2026-12-01_newman_gate-falla.png`](../evidencia/testing/2026-12-01_newman_gate-falla.png) |
| Panel de SonarCloud (Summary, Overall Code)                                    | [`2026-12-01_sonarcloud_panel.png`](../evidencia/calidad/2026-12-01_sonarcloud_panel.png)                                                                                                                   |
| Condiciones del quality gate (Tero)                                            | [`2026125-sonarcloud-quality-gate.png`](../evidencia/testing/2026125-sonarcloud-quality-gate.png)                                                                                                     |
| Lista de issues de seguridad y confiabilidad (exportada de SonarCloud) | [`2026-12-05_sonarcloud_issues.md`](../evidencia/calidad/2026-12-05_sonarcloud_issues.md) y [`.json`](../evidencia/calidad/2026-12-05_sonarcloud_issues-security-reliability.json) |
| Prueba manual del flujo: cambio de precio en admin y su efecto en la tienda | [`2026124_testing-cambio-precio-auriculares.png`](../evidencia/testing/funcional/2026124_testing-cambio-precio-auriculares.png), [`..._final.png`](../evidencia/testing/funcional/2026124_testing-cambio-precio-auriculares-final.png), [`2026124_testing-Ui-luego-modificacion-precio-auriculares.png`](../evidencia/testing/funcional/2026124_testing-Ui-luego-modificacion-precio-auriculares.png) |
| Prueba manual del flujo: carrito, compra y pedido en admin | [`2026124_testing-carrito-agregar-producto.webp.png`](../evidencia/testing/funcional/2026124_testing-carrito-agregar-producto.webp.png), [`2026124_testing-compra-realizada.png`](../evidencia/testing/funcional/2026124_testing-compra-realizada.png), [`2026124_testin-vista-admin-pedidos.png`](../evidencia/testing/funcional/2026124_testin-vista-admin-pedidos.png) |

![Newman pasando en el CI](../evidencia/testing/2026-11-15_newman_ci-verde.png)

![Quality gate Tero en SonarCloud](../evidencia/testing/2026125-sonarcloud-quality-gate.png)
