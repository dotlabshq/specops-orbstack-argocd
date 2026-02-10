#!/usr/bin/env bash
# validation/post-deploy/check-argocd.sh — Verify ArgoCD health and sync status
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
ARGOCD_NS="argocd"

echo ""
echo "=========================================="
echo "  ArgoCD Health Check"
echo "=========================================="
echo ""

# ----- ArgoCD namespace exists -----
if kubectl get namespace "$ARGOCD_NS" &>/dev/null; then
  ok "Namespace '$ARGOCD_NS' exists"
else
  fail "Namespace '$ARGOCD_NS' not found"
  exit 5
fi

# ----- ArgoCD pods -----
NOT_RUNNING=$(kubectl get pods -n "$ARGOCD_NS" --no-headers 2>/dev/null | grep -v -E "Running|Completed" || true)
TOTAL=$(kubectl get pods -n "$ARGOCD_NS" --no-headers 2>/dev/null | wc -l | tr -d ' ')

if [[ -z "$NOT_RUNNING" && "$TOTAL" -gt 0 ]]; then
  ok "ArgoCD: all $TOTAL pods Running/Completed"
else
  warn "Some ArgoCD pods are not Running:"
  echo "$NOT_RUNNING"
  ((ERRORS++))
fi

# ----- ArgoCD server reachable -----
if kubectl -n "$ARGOCD_NS" get svc argocd-server &>/dev/null; then
  ok "ArgoCD server service exists"
else
  fail "ArgoCD server service not found"
  ((ERRORS++))
fi

# ----- Applications -----
APP_COUNT=$(kubectl -n "$ARGOCD_NS" get applications --no-headers 2>/dev/null | wc -l | tr -d ' ')
if [[ "$APP_COUNT" -gt 0 ]]; then
  ok "ArgoCD Applications found: $APP_COUNT"

  # Check each application
  while IFS= read -r line; do
    APP_NAME=$(echo "$line" | awk '{print $1}')
    SYNC=$(kubectl -n "$ARGOCD_NS" get application "$APP_NAME" -o jsonpath='{.status.sync.status}' 2>/dev/null || echo "Unknown")
    HEALTH=$(kubectl -n "$ARGOCD_NS" get application "$APP_NAME" -o jsonpath='{.status.health.status}' 2>/dev/null || echo "Unknown")

    if [[ "$SYNC" == "Synced" && "$HEALTH" == "Healthy" ]]; then
      ok "  $APP_NAME: Synced, Healthy"
    elif [[ "$SYNC" == "Synced" ]]; then
      warn "  $APP_NAME: Synced but $HEALTH"
    else
      warn "  $APP_NAME: sync=$SYNC health=$HEALTH"
    fi
  done < <(kubectl -n "$ARGOCD_NS" get applications --no-headers 2>/dev/null)
else
  warn "No ArgoCD Applications found yet"
fi

# ----- Admin password -----
if kubectl -n "$ARGOCD_NS" get secret argocd-initial-admin-secret &>/dev/null; then
  ok "Initial admin secret exists"
  echo "     Password: kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d"
else
  warn "Initial admin secret not found (may have been deleted)"
fi

echo ""

if [[ $ERRORS -gt 0 ]]; then
  fail "$ERRORS check(s) failed."
  exit 5
fi

ok "ArgoCD is healthy."
echo ""
