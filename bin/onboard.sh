#!/usr/bin/env bash
# Alta de un repo en la pipeline estándar.
#
#   bin/onboard.sh <owner/repo> [--python] [--ref v1] [--node-version 22] [--codeql] [--skip-protection] [--dry-run]
#
# - Crea/actualiza .github/workflows/ci.yml (caller) y .github/dependabot.yml en main.
# - Borra .github/workflows/codeql.yml si existe (el reusable ya lo incluye).
# - Activa Dependabot security updates (gratis también en repos privados).
# - Intenta aplicar branch protection en main; si el plan no lo permite, avisa y sigue.
set -euo pipefail

usage() { grep '^#' "$0" | head -4; exit 1; }
[[ $# -ge 1 ]] || usage

REPO="$1"; shift
REF="v1"
NODE_VERSION=""
CODEQL=false
PYTHON=false
SKIP_PROTECTION=false
DRY_RUN=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ref) REF="$2"; shift 2 ;;
    --node-version) NODE_VERSION="$2"; shift 2 ;;
    --python) PYTHON=true; shift ;;
    --codeql) CODEQL=true; shift ;;
    --skip-protection) SKIP_PROTECTION=true; shift ;;
    --dry-run) DRY_RUN=true; shift ;;
    *) echo "argumento desconocido: $1" >&2; usage ;;
  esac
done

upsert_file() { # <path> <local-file> [commit-msg]
  local path="$1" file="$2" msg="${3:-"ci: onboard pipeline estándar"}" sha payload
  if [[ "$DRY_RUN" == true ]]; then
    echo "  [dry] upsert $path"
    return 0
  fi
  sha=$(gh api "repos/$REPO/contents/$path" --jq .sha 2>/dev/null || true)
  payload=$(python3 -c 'import json,sys; msg,b,branch,sha=sys.argv[1:5]; d={"message":msg,"content":b,"branch":branch}; d.update({"sha":sha} if sha else {}); print(json.dumps(d))' \
    "$msg" "$(base64 -w0 "$file")" "main" "$sha")
  if gh api -X PUT "repos/$REPO/contents/$path" --input <(printf '%s' "$payload") --jq '.commit.sha' 2>/dev/null; then
    echo "  ✓ $path"
  else
    echo "  ○ $path sin cambios"
  fi
}

delete_file() { # <path>
  local path="$1" sha
  if [[ "$DRY_RUN" == true ]]; then
    echo "  [dry] delete $path"
    return 0
  fi
  sha=$(gh api "repos/$REPO/contents/$path" --jq .sha 2>/dev/null || true)
  if [[ -z "$sha" ]]; then
    return 0
  fi
  if gh api -X DELETE "repos/$REPO/contents/$path" \
    -f message="ci: remove $path (ahora en pipeline reusable)" -f sha="$sha" --jq '.commit.sha' 2>/dev/null; then
    echo "  − $path (duplicado, el reusable lo incluye)"
  else
    echo "  ○ $path ya no existe en main"
  fi
}

echo "Alta de $REPO (pipeline @$REF)"

VISIBILITY=$(gh api "repos/$REPO" --jq .visibility 2>/dev/null || echo "unknown")
if [[ "$VISIBILITY" == "public" ]]; then
  echo "  ⚠ Repo público: GitHub solo permite a repos públicos llamar reusables PÚBLICOS."
  echo "    Opciones: (a) hacer público pipeline-templates, (b) pipeline inline en este repo."
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

if [[ "$PYTHON" == true ]]; then
  WF="python.yml"
  CONTEXTS=('ci / Lint (ruff)' 'ci / Type-check (mypy)' 'ci / Tests' 'ci / Dependency audit' 'ci / Secret scanning / Secret scanning')
else
  WF="ci.yml"
  CONTEXTS=('ci / Build & type-check' 'ci / Secret scanning / Secret scanning' 'ci / Dependency audit')
fi
if [[ "$CODEQL" == true ]]; then
  CONTEXTS+=('ci / CodeQL Analyze')
fi
PROTECTION_CONTEXTS=$(printf '"%s",' "${CONTEXTS[@]}")
PROTECTION_CONTEXTS=${PROTECTION_CONTEXTS%,}

CALLER="$TMP/ci.yml"
{
  cat <<EOF
name: CI

on:
  push:
    branches: [main]
  pull_request:

permissions:
  contents: read
  security-events: write

concurrency:
  group: ci-\${{ github.ref }}
  cancel-in-progress: true

jobs:
  ci:
    uses: AlonsoMad/pipeline-templates/.github/workflows/$WF@$REF
    with:
EOF
  if [[ "$PYTHON" == true ]]; then
    echo "      coverage-min: 80"
  elif [[ -n "$NODE_VERSION" ]]; then
    echo "      node-version: \"$NODE_VERSION\""
  else
    echo "      node-version-file: .nvmrc"
  fi
  echo "      codeql: $CODEQL"
} > "$CALLER"

if [[ "$PYTHON" == true ]]; then
  ECOSYSTEM="pip"
else
  ECOSYSTEM="npm"
fi

DEPENDABOT="$TMP/dependabot.yml"
cat > "$DEPENDABOT" <<EOF
version: 2
updates:
  - package-ecosystem: $ECOSYSTEM
    directory: /
    schedule:
      interval: weekly
    groups:
      minor-and-patch:
        update-types:
          - minor
          - patch

  - package-ecosystem: github-actions
    directory: /
    schedule:
      interval: weekly
EOF

upsert_file ".github/workflows/ci.yml" "$CALLER" "ci: caller de pipeline-templates@$REF"
delete_file ".github/workflows/codeql.yml"
upsert_file ".github/dependabot.yml" "$DEPENDABOT" "ci: dependabot semanal (npm + actions)"

if [[ "$DRY_RUN" == true ]]; then
  echo "  [dry] vulnerability-alerts + automated-security-fixes"
else
  gh api -X PUT "repos/$REPO/vulnerability-alerts" >/dev/null 2>&1 || true
  gh api -X PUT "repos/$REPO/automated-security-fixes" >/dev/null 2>&1 \
    && echo "  ✓ Dependabot security updates activado" \
    || echo "  ✗ No se pudo activar Dependabot security updates"
fi

if [[ "$SKIP_PROTECTION" == true ]]; then
  echo "  ○ branch protection omitido (--skip-protection)"
elif [[ "$DRY_RUN" == true ]]; then
  echo "  [dry] branch protection"
else
  PAYLOAD='{"required_status_checks": {"strict": true, "contexts": ['"$PROTECTION_CONTEXTS"']}, "required_pull_request_reviews": null, "enforce_admins": false, "restrictions": null, "allow_force_pushes": false, "allow_deletions": false}'
  if gh api -X PUT "repos/$REPO/branches/main/protection" --input <(printf '%s' "$PAYLOAD") >/dev/null 2>&1; then
    echo "  ✓ Branch protection en main: checks obligatorios + sin force-push"
  else
    echo "  ✗ Branch protection no aplicable (plan gratuito en repo privado)."
    echo "    GitHub Pro (~4 USD/mes) o repo público la desbloquea; reintenta sin --skip-protection."
  fi
fi

if [[ "$DRY_RUN" == true ]]; then
  echo "--- caller generado (.github/workflows/ci.yml) ---"
  cat "$CALLER"
else
  echo "Hecho. La CI correrá en el push a main; verifícala con: gh run list -R $REPO -L 1"
fi
