#!/usr/bin/env bash
# validation/pre-deploy/check-cluster.sh — Verify OrbStack K8s cluster readiness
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
echo "  Cluster Readiness Check"
echo "=========================================="
echo ""

# ----- Context -----
if kubectl config current-context 2>/dev/null | grep -q "orbstack"; then
  ok "kubectl context: orbstack"
else
  fail "kubectl context is not 'orbstack'. Run: kubectl config use-context orbstack"
  ((ERRORS++))
fi

# ----- Node Ready -----
NODE_STATUS=$(kubectl get nodes -o jsonpath='{.items[*].status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || echo "")
if [[ "$NODE_STATUS" == *"True"* ]]; then
  NODE_NAME=$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
  ok "Node $NODE_NAME: Ready"
else
  fail "No nodes in Ready state"
  ((ERRORS++))
fi

# ----- API Server -----
HEALTHZ=$(kubectl get --raw /healthz 2>/dev/null || echo "")
if [[ "$HEALTHZ" == "ok" ]]; then
  ok "API server: healthy"
else
  fail "API server /healthz did not return 'ok'"
  ((ERRORS++))
fi

# ----- CoreDNS -----
COREDNS_READY=$(kubectl -n kube-system get deploy coredns -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
if [[ "$COREDNS_READY" -ge 1 ]]; then
  ok "CoreDNS: $COREDNS_READY replica(s) ready"
else
  fail "CoreDNS has no ready replicas"
  ((ERRORS++))
fi

# ----- kube-system pods -----
NOT_RUNNING=$(kubectl get pods -n kube-system --no-headers 2>/dev/null | grep -v -E "Running|Completed" || true)
if [[ -z "$NOT_RUNNING" ]]; then
  TOTAL=$(kubectl get pods -n kube-system --no-headers 2>/dev/null | wc -l | tr -d ' ')
  ok "kube-system: all $TOTAL pods Running/Completed"
else
  warn "Some kube-system pods are not Running:"
  echo "$NOT_RUNNING"
  ((ERRORS++))
fi

echo ""

if [[ $ERRORS -gt 0 ]]; then
  fail "$ERRORS check(s) failed."
  exit 2
fi

ok "Cluster is ready for ArgoCD installation."
echo ""
