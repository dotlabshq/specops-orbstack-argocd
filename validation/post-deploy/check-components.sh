#!/usr/bin/env bash
# validation/post-deploy/check-components.sh — Verify infrastructure component health
set -euo pipefail

# ----- Colors -----
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

ok()   { echo -e "${GREEN}[OK]${NC}   $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
fail() { echo -e "${RED}[FAIL]${NC} $1"; }

ERRORS=0

echo ""
echo "=========================================="
echo "  Infrastructure Components Health Check"
echo "=========================================="
echo ""

# ----- Check pods in a namespace -----
check_namespace_pods() {
  local ns="$1"
  local label="$2"

  if ! kubectl get namespace "$ns" &>/dev/null; then
    warn "$label: namespace '$ns' not found"
    ((ERRORS++))
    return
  fi

  local total not_running
  total=$(kubectl get pods -n "$ns" --no-headers 2>/dev/null | wc -l | tr -d ' ')
  not_running=$(kubectl get pods -n "$ns" --no-headers 2>/dev/null | grep -v -E "Running|Completed" || true)

  if [[ "$total" -eq 0 ]]; then
    warn "$label: no pods found in namespace '$ns'"
    ((ERRORS++))
  elif [[ -z "$not_running" ]]; then
    ok "$label: all $total pods Running ($ns)"
  else
    warn "$label: $total pods, some not Running:"
    echo "$not_running" | sed 's/^/     /'
    ((ERRORS++))
  fi
}

# ----- Check each component -----
check_namespace_pods "ingress-nginx"  "ingress-nginx"
check_namespace_pods "cert-manager"   "cert-manager"
check_namespace_pods "sealed-secrets" "sealed-secrets"
check_namespace_pods "monitoring"     "kube-prometheus-stack"

# ----- ClusterIssuer status -----
echo ""
if kubectl get clusterissuer local-ca-issuer &>/dev/null; then
  READY=$(kubectl get clusterissuer local-ca-issuer -o jsonpath='{.status.conditions[0].status}' 2>/dev/null || echo "Unknown")
  if [[ "$READY" == "True" ]]; then
    ok "ClusterIssuer local-ca-issuer: Ready"
  else
    warn "ClusterIssuer local-ca-issuer: status=$READY (cert-manager may still be starting)"
  fi
else
  warn "ClusterIssuer local-ca-issuer not found (cert-manager may not be synced yet)"
fi

# ----- IngressClass -----
if kubectl get ingressclass nginx &>/dev/null; then
  ok "IngressClass 'nginx' available"
else
  warn "IngressClass 'nginx' not found (ingress-nginx may not be synced yet)"
fi

echo ""

if [[ $ERRORS -gt 0 ]]; then
  warn "$ERRORS component check(s) had issues. Components may still be syncing."
  exit 5
fi

ok "All infrastructure components are healthy."
echo ""
