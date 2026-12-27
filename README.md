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
