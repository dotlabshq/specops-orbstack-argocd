#!/usr/bin/env bash
# scripts/prerequisites.sh — Check and install required CLI tools
# Idempotent: safe to run multiple times
set -euo pipefail

# ----- Colors -----
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

ok()   { echo -e "${GREEN}[OK]${NC}   $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
fail() { echo -e "${RED}[FAIL]${NC} $1"; }

# ----- Homebrew check -----
check_homebrew() {
  if ! command -v brew &>/dev/null; then
    fail "Homebrew is not installed."
    echo "  Install it from https://brew.sh:"
    echo '  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
    return 1
  fi
  ok "Homebrew $(brew --version | head -1 | awk '{print $2}')"
}

# ----- Generic tool check/install -----
ensure_tool() {
  local name="$1"
  local brew_pkg="${2:-$name}"
  local version_cmd="${3:---version}"

  if command -v "$name" &>/dev/null; then
    local ver
    ver=$("$name" $version_cmd 2>&1 | head -1)
    ok "$name: $ver"
    return 0
  fi

  warn "$name not found — installing via Homebrew..."
  if brew install "$brew_pkg"; then
    local ver
    ver=$("$name" $version_cmd 2>&1 | head -1)
    ok "$name installed: $ver"
  else
    fail "Failed to install $name via 'brew install $brew_pkg'"
    return 1
  fi
}

# ----- OrbStack check -----
check_orbstack() {
  if ! command -v orb &>/dev/null; then
    fail "OrbStack is not installed."
    echo "  Install: brew install orbstack"
    echo "  Or download from https://orbstack.dev"
    return 1
  fi

  # Check if OrbStack is running
  if orb status 2>/dev/null | grep -qi "running"; then
    ok "OrbStack is running"
  else
    warn "OrbStack may not be running — attempting to start..."
    orb start 2>/dev/null || true
    sleep 3
    if orb status 2>/dev/null | grep -qi "running"; then
      ok "OrbStack started"
    else
      fail "Could not verify OrbStack status. Please start OrbStack manually."
      return 1
    fi
  fi
}

# ----- Kubernetes check -----
check_kubernetes() {
  # Verify orbstack context exists
  if ! kubectl config get-contexts -o name 2>/dev/null | grep -q "^orbstack$"; then
    warn "kubectl context 'orbstack' not found — is Kubernetes enabled in OrbStack?"
    echo "  Enable in: OrbStack → Settings → Kubernetes"
    echo "  Or run: orb start k8s"
    return 1
  fi

  # Switch to orbstack context
  kubectl config use-context orbstack &>/dev/null
  ok "kubectl context set to 'orbstack'"

  # Verify cluster is reachable
  if kubectl cluster-info &>/dev/null; then
    ok "Kubernetes cluster is reachable"
  else
    fail "Cannot connect to Kubernetes cluster"
    return 1
  fi
}

# ----- Main -----
main() {
  echo ""
  echo "=========================================="
  echo "  Prerequisites Check"
  echo "=========================================="
  echo ""

  local errors=0

  # 1. Homebrew
  check_homebrew || ((errors++))

  # 2. OrbStack
  check_orbstack || ((errors++))

  # 3. Kubernetes connectivity
  check_kubernetes || ((errors++))

  # 4. CLI tools
  ensure_tool "kubectl"     "kubectl"     "version --client --short 2>/dev/null || kubectl version --client" || ((errors++))
  ensure_tool "helm"        "helm"        "version --short"                                                  || ((errors++))
  ensure_tool "kustomize"   "kustomize"   "version --short"                                                  || ((errors++))
  ensure_tool "kubeseal"    "kubeseal"    "--version"                                                         || ((errors++))
  ensure_tool "kubeconform" "kubeconform" "-v"                                                                || ((errors++))

  echo ""

  if [[ $errors -gt 0 ]]; then
    fail "$errors prerequisite(s) failed. Please fix and re-run."
    exit 1
  fi

  ok "All prerequisites satisfied."
  echo ""
}

main "$@"
