# Pipeline CI/CD estándar (reusable)

Pipeline única para todos los repos: type-check + build, gitleaks,
auditoría de dependencias y CodeQL (opcional). Los repos se dan de alta
con `bin/onboard.sh <owner/repo>`.

## Alta manual (sin script)

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:

permissions:
  contents: read
  security-events: write

jobs:
  ci:
    uses: <owner>/pipeline-templates/.github/workflows/ci.yml@v1
```

## Inputs del reusable

| Input | Default | Descripción |
|---|---|---|
| `node-version` | `""` | Versión fija de Node; si va vacía usa `node-version-file` |
| `node-version-file` | `.nvmrc` | Fichero con la versión de Node |
| `check-command` | `npm run check` | Type-check/lint; vacío para saltarlo |
| `build-command` | `npm run build` | Build; vacío para saltarlo |
| `install-command` | `npm ci` | Instalación de dependencias |
| `audit-level` | `high` | Severidad mínima que rompe `npm audit` |
| `codeql` | `false` | SAST; solo en repos públicos (CodeQL gratuito) |

## Variante Python (`python.yml`)

```yaml
jobs:
  ci:
    uses: AlonsoMad/pipeline-templates/.github/workflows/python.yml@v1
    with:
      coverage-min: 80
```

| Input | Default | Descripción |
|---|---|---|
| `python-version` | `3.13` | Versión de Python |
| `working-directory` | `.` | Subdirectorio del proyecto (monorepos) |
| `lint` | `true` | Ruff: `check` + `format --check` |
| `typecheck` | `true` | Mypy (se inyecta en CI) |
| `test-command` | `""` | Comando custom (se ejecuta dentro del env del proyecto); vacío = pytest + coverage |
| `pytest-select` | `""` | Args de selección de pytest, p. ej. `-m "not slow and not gui"` |
| `test-deps` | `""` | Paquetes extra en el env de tests (p. ej. `pytest-qt`) |
| `coverage-min` | `80` | Cobertura mínima (%) |
| `codeql` | `false` | SAST (solo gratuito en repos públicos) |

### Convenciones que asume (y conviene seguir)

- `pyproject.toml` (PEP 621) en la raíz del proyecto, con deps de dev.
- Gestor: si existe `uv.lock` usa `uv` (`sync --frozen`); si no, `pip`
  (con `requirements*.txt` opcionales). Haz commit del `uv.lock` si usas uv.
- Tests: los descubre `pytest` (conviención: `tests/`).
- `pytest-cov` se inyecta en CI con `--cov-branch`; no hace falta pinning.
- El alta con `--python` también intenta branch protection con los checks
  `CI / Lint (ruff)`, `CI / Type-check (mypy)`, `CI / Tests`,
  `CI / Dependency audit`, `CI / Secret scanning`.

### Self-test

El propio repo verifica la pipeline en cada push a main (`selftest.yml`)
contra `demo/` (ruta uv) y `demo-pip/` (ruta pip). Antes de mover el tag
`v1`, el self-test debe estar en verde.

## Acceso entre repos (visibilidad)

| Caller | Puede llamar reusables de |
|---|---|
| privado | privados y públicos |
| público | **solo públicos** |

Si un repo público debe usar esta pipeline y `pipeline-templates` es
privado, las opciones son hacerlo público o usar una pipeline inline en
ese repo (la Access policy solo aplica a callers privados).

## Acceso entre repos privados

Los reusables de repos privados solo son accesibles desde su propio repo
por defecto. Este repo ya lo tiene habilitado vía API:

```bash
gh api -X PUT repos/AlonsoMad/pipeline-templates/actions/permissions/access \
  -f access_level=user
```

## Alta automatizada

```bash
bin/onboard.sh owner/repo [--node-version 22] [--codeql]
```

Crea/actualiza el caller de CI y dependabot.yml en `main`, borra
workflows duplicados conocidos, activa Dependabot security updates e
intenta aplicar branch protection (requiere plan de pago en repos
privados; si no está disponible avisa y sigue).
