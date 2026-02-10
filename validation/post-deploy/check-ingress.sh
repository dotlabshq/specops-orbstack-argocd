#!/usr/bin/env bash
# validation/post-deploy/check-ingress.sh — Verify ingress routing via *.k8s.orb.local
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
echo "  Ingress Routing Check"
echo "=========================================="
echo ""

# ----- Check endpoint reachability -----
check_url() {
  local name="$1"
  local url="$2"
  local expected_codes="${3:-200,302}"

  local http_code
  http_code=$(curl -sk -o /dev/null -w '%{http_code}' --connect-timeout 5 --max-time 10 "$url" 2>/dev/null || echo "000")

  if echo "$expected_codes" | grep -q "$http_code"; then
    ok "$name: $url → HTTP $http_code"
  elif [[ "$http_code" == "000" ]]; then
    warn "$name: $url → connection failed (DNS or ingress not ready)"
    ((ERRORS++))
  else
    warn "$name: $url → HTTP $http_code (expected $expected_codes)"
    ((ERRORS++))
  fi
}

# ----- Check ArgoCD UI -----
check_url "ArgoCD UI" "https://argocd.k8s.orb.local" "200,302,307"

# ----- Check Grafana -----
check_url "Grafana" "https://grafana.k8s.orb.local" "200,302"

echo ""

if [[ $ERRORS -gt 0 ]]; then
  warn "$ERRORS ingress check(s) failed. Ingress or DNS may not be ready yet."
  echo "  Troubleshooting:"
  echo "    - Verify ingress-nginx pods: kubectl -n ingress-nginx get pods"
  echo "    - Verify LoadBalancer IP: kubectl -n ingress-nginx get svc"
  echo "    - Verify OrbStack DNS: nslookup argocd.k8s.orb.local"
  exit 5
fi

ok "All ingress routes are working."
echo ""
