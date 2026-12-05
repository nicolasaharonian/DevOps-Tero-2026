# Issues de SonarCloud: seguridad y confiabilidad

Exportados el 05/12/2026 desde la API de SonarCloud (proyecto `nicolasaharonian_DevOps-Tero-2026`, rama `main`, issues abiertos).
Fuente completa: `2026-12-05_sonarcloud_issues-security-reliability.json`.

Se obtienen con la sesión de SonarCloud abierta, entrando a:

```
https://sonarcloud.io/api/issues/search?componentKeys=nicolasaharonian_DevOps-Tero-2026&impactSoftwareQualities=SECURITY,RELIABILITY&issueStatuses=OPEN,CONFIRMED&ps=100
```

## Seguridad (11)

| Severidad | Regla              | Archivo                   | Línea | Mensaje                                                                                               | Detectado  |
| --------- | ------------------ | ------------------------- | ----- | ----------------------------------------------------------------------------------------------------- | ---------- |
| Media     | `docker:S6505`     | `src/admin/Dockerfile`    | 5     | Omitting "--ignore-scripts" allows lifecycle scripts to run during package installation.              | 2026-11-07 |
| Media     | `docker:S8541`     | `src/cart/Dockerfile`     | 13    | Omitting "--only-binary :all:" can lead to the execution of setup scripts. Make sure it is safe here. | 2026-11-07 |
| Media     | `docker:S8544`     | `src/cart/Dockerfile`     | 13    | Using dependencies without locking resolved versions is security-sensitive.                           | 2026-11-07 |
| Media     | `docker:S6505`     | `src/checkout/Dockerfile` | 6     | Lifecycle scripts are enabled by default in Yarn v2+.                                                 | 2026-11-07 |
| Media     | `docker:S6505`     | `src/ui/Dockerfile`       | 5     | Omitting "--ignore-scripts" allows lifecycle scripts to run during package installation.              | 2026-11-07 |
| Baja      | `typescript:S5689` | `src/admin/src/app.ts`    | 8     | This framework implicitly discloses version information by default. Make sure it is safe here.        | 2026-10-13 |
| Baja      | `typescript:S5689` | `src/ui/src/app.ts`       | 5     | This framework implicitly discloses version information by default. Make sure it is safe here.        | 2026-10-13 |
| Baja      | `typescript:S5332` | `src/ui/src/app.ts`       | 7     | Using http protocol is insecure. Use https instead.                                                   | 2026-10-13 |
| Baja      | `typescript:S5332` | `src/ui/src/app.ts`       | 8     | Using http protocol is insecure. Use https instead.                                                   | 2026-10-13 |
| Baja      | `typescript:S5332` | `src/ui/src/app.ts`       | 9     | Using http protocol is insecure. Use https instead.                                                   | 2026-10-13 |
| Baja      | `typescript:S5332` | `src/ui/src/app.ts`       | 10    | Using http protocol is insecure. Use https instead.                                                   | 2026-10-13 |

## Confiabilidad (6)

| Severidad | Regla              | Archivo                                                             | Línea | Mensaje                                                                                                                                                             | Detectado  |
| --------- | ------------------ | ------------------------------------------------------------------- | ----- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------- |
| Media     | `typescript:S7773` | `src/admin/src/app.ts`                                              | 16    | Prefer `Number.parseInt` over `parseInt`.                                                                                                                           | 2026-10-13 |
| Media     | `typescript:S7773` | `src/admin/src/app.ts`                                              | 153   | Prefer `Number.parseInt` over `parseInt`.                                                                                                                           | 2026-10-13 |
| Media     | `go:S8239`         | `src/catalog/main.go`                                               | 144   | Use the available context variable 'ctx' instead of creating a new background context.                                                                              | 2026-10-13 |
| Media     | `typescript:S9383` | `src/checkout/src/main.ts`                                          | 13    | Promises must be awaited, end with a call to .catch, end with a call to .then with a rejection handler or be explicitly marked as ignored with the `void` operator. | 2026-10-13 |
| Media     | `typescript:S7773` | `src/ui/src/app.ts`                                                 | 25    | Prefer `Number.parseInt` over `parseInt`.                                                                                                                           | 2026-10-13 |
| Baja      | `typescript:S7503` | `src/checkout/src/checkout/repositories/RedisCheckoutRepository.ts` | 19    | Review this async function: it has no await expression.                                                                                                             | 2026-10-13 |

El análisis de cada issue y la decisión tomada (corregir, riesgo aceptado o deuda) están en `docs/calidad/informe-calidad.md`.
