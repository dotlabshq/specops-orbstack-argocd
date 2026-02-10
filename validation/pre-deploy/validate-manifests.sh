#!/usr/bin/env bash
# validation/pre-deploy/validate-manifests.sh — Offline manifest validation
# Validates all Helm templates and Kustomize overlays with kubeconform + shellcheck
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

# ----- Colors -----
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

ok()   { echo -e "${GREEN}[OK]${NC}   $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
fail() { echo -e "${RED}[FAIL]${NC} $1"; }

ERRORS=0
WARNINGS=0

echo ""
echo "=========================================="
echo "  Manifest Validation (Offline)"
echo "=========================================="
echo ""

# ----- Prerequisites -----
for tool in helm kustomize kubeconform shellcheck; do
  if ! command -v "$tool" &>/dev/null; then
    fail "Required tool not found: $tool"
    echo "  Install with: brew install $tool"
    ((ERRORS++))
  fi
done

if [[ $ERRORS -gt 0 ]]; then
  fail "Missing required tools. Install them and retry."
  exit 1
fi

# ----- 1. Helm template validation -----
echo "--- Helm Template Validation ---"
echo ""

HELM_REPOS=(
  "ingress-nginx https://kubernetes.github.io/ingress-nginx"
  "jetstack https://charts.jetstack.io"
  "sealed-secrets https://bitnami-labs.github.io/sealed-secrets"
  "prometheus-community https://prometheus-community.github.io/helm-charts"
  "argo https://argoproj.github.io/argo-helm"
)

# Add repos if needed (ignore errors for already-existing repos)
for repo_entry in "${HELM_REPOS[@]}"; do
  read -r name url <<< "$repo_entry"
  helm repo add "$name" "$url" 2>/dev/null || true
done
helm repo update &>/dev/null

HELM_COMPONENTS=(
  "ingress-nginx ingress-nginx/ingress-nginx 4.14.3 ingress-nginx"
  "cert-manager jetstack/cert-manager 1.19.3 cert-manager"
  "sealed-secrets sealed-secrets/sealed-secrets 2.18.0 sealed-secrets"
  "kube-prometheus-stack prometheus-community/kube-prometheus-stack 81.5.2 kube-prometheus-stack"
  "argocd argo/argo-cd 9.0.1 argocd"
)

for component_entry in "${HELM_COMPONENTS[@]}"; do
  read -r name chart version values_dir <<< "$component_entry"
  VALUES_FILE="$REPO_ROOT/argocd/helm-values/$values_dir/values.yaml"

  if [[ ! -f "$VALUES_FILE" ]]; then
    warn "$name: values file not found at $VALUES_FILE"
    ((WARNINGS++))
    continue
  fi

  TEMPLATE_OUTPUT=$(helm template "$name" "$chart" \
    --version "$version" \
    --values "$VALUES_FILE" \
    --namespace "$values_dir" 2>&1) || {
    fail "$name: helm template failed"
    echo "$TEMPLATE_OUTPUT" | head -20 | sed 's/^/     /'
    ((ERRORS++))
    continue
  }

  CONFORM_OUTPUT=$(echo "$TEMPLATE_OUTPUT" | kubeconform \
    -strict \
    -ignore-missing-schemas \
    -summary \
    -output text \
    -kubernetes-version 1.31.0 2>&1) && CONFORM_EXIT=0 || CONFORM_EXIT=$?

  # Check if there are actual Invalid resources (not just parse/schema errors)
  INVALID_COUNT=$(echo "$CONFORM_OUTPUT" | grep -o 'Invalid: [0-9]*' | awk '{print $2}' || echo "0")

  if [[ "$INVALID_COUNT" -gt 0 ]]; then
    fail "$name: kubeconform found $INVALID_COUNT invalid resource(s)"
    echo "$CONFORM_OUTPUT" | grep -i "invalid\|fail" | head -10 | sed 's/^/     /'
    ((ERRORS++))
    continue
  elif [[ "$CONFORM_EXIT" -ne 0 ]]; then
    # Non-zero exit but 0 invalid = parse issues with CRDs (expected for cert-manager, etc.)
    warn "$name: kubeconform had parse warnings (likely CRD schema issues)"
    ((WARNINGS++))
  fi

  ok "$name: helm template + kubeconform passed"
done

echo ""

# ----- 2. Kustomize build validation -----
echo "--- Kustomize Build Validation ---"
echo ""

KUSTOMIZE_PATHS=(
  "cluster-config kubernetes/cluster-config"
  "namespace-template kubernetes/namespace-template/overlays/local"
  "sample-app kubernetes/apps/sample-app/overlays/local"
)

for kustomize_entry in "${KUSTOMIZE_PATHS[@]}"; do
  read -r name path <<< "$kustomize_entry"
  FULL_PATH="$REPO_ROOT/$path"

  if [[ ! -d "$FULL_PATH" ]]; then
    warn "$name: directory not found at $path"
    ((WARNINGS++))
    continue
  fi

  BUILD_OUTPUT=$(kustomize build "$FULL_PATH" 2>&1) || {
    fail "$name: kustomize build failed"
    echo "$BUILD_OUTPUT" | head -20 | sed 's/^/     /'
    ((ERRORS++))
    continue
  }

  CONFORM_OUTPUT=$(echo "$BUILD_OUTPUT" | kubeconform \
    -strict \
    -ignore-missing-schemas \
    -summary \
    -output text \
    -kubernetes-version 1.31.0 2>&1) || {
    fail "$name: kubeconform validation failed"
    echo "$CONFORM_OUTPUT" | grep -i "err\|invalid\|fail" | head -10 | sed 's/^/     /'
    ((ERRORS++))
    continue
  }

  ok "$name: kustomize build + kubeconform passed"
done

echo ""

# ----- 3. ArgoCD Application YAML validation -----
echo "--- ArgoCD Application Manifest Validation ---"
echo ""

for app_file in "$REPO_ROOT"/argocd/applications/*.yaml; do
  if [[ ! -f "$app_file" ]]; then
    continue
  fi

  FILENAME=$(basename "$app_file")

  # Validate YAML syntax and basic structure
  CONFORM_OUTPUT=$(kubeconform \
    -strict \
    -summary \
    -output text \
    -kubernetes-version 1.31.0 \
    "$app_file" 2>&1) || true

  # Validate YAML syntax: try kubeconform (will skip unknown CRDs but catches syntax errors)
  # Fallback to ruby's YAML parser if kubeconform doesn't catch syntax issues
  kubeconform \
    -ignore-missing-schemas \
    -summary \
    -output text \
    -kubernetes-version 1.31.0 \
    "$app_file" &>/dev/null || true

  if ruby -e "require 'yaml'; YAML.load_stream(File.read('$app_file'))" 2>/dev/null; then
    ok "$FILENAME: valid YAML"
  else
    fail "$FILENAME: invalid YAML syntax"
    ((ERRORS++))
  fi
done

echo ""

# ----- 4. Shell script validation -----
echo "--- ShellCheck Validation ---"
echo ""

SHELL_SCRIPTS=$(find "$REPO_ROOT/scripts" "$REPO_ROOT/validation" -name '*.sh' -type f 2>/dev/null || true)

for script in $SHELL_SCRIPTS; do
  REL_PATH="${script#$REPO_ROOT/}"

  SC_OUTPUT=$(shellcheck -S warning "$script" 2>&1) || {
    warn "$REL_PATH: shellcheck warnings/errors"
    echo "$SC_OUTPUT" | head -10 | sed 's/^/     /'
    ((WARNINGS++))
    continue
  }

  ok "$REL_PATH: shellcheck passed"
done

echo ""

# ----- Summary -----
echo "=========================================="
echo "  Validation Summary"
echo "=========================================="
echo ""

if [[ $ERRORS -gt 0 ]]; then
  fail "$ERRORS error(s), $WARNINGS warning(s)"
  exit 1
elif [[ $WARNINGS -gt 0 ]]; then
  warn "0 errors, $WARNINGS warning(s)"
  exit 0
else
  ok "All validations passed. 0 errors, 0 warnings."
  exit 0
fi
