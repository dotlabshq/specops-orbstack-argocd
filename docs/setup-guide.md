# Setup Guide: OrbStack, Kubernetes & ArgoCD

This guide walks you through the entire process of setting up a local Kubernetes development platform from scratch on macOS ARM (Apple Silicon).

---

## Table of Contents

1. [Prerequisites](#1-prerequisites)
2. [OrbStack Installation](#2-orbstack-installation)
3. [Kubernetes Verification](#3-kubernetes-verification)
4. [CLI Tools Installation](#4-cli-tools-installation)
5. [Cloning the Project](#5-cloning-the-project)
6. [ArgoCD Bootstrap](#6-argocd-bootstrap)
7. [Installation Verification](#7-installation-verification)
8. [Accessing Services](#8-accessing-services)
9. [Common Issues and Solutions](#9-common-issues-and-solutions)

---

## 1. Prerequisites

| Requirement | Minimum | Notes |
|-------------|---------|-------|
| macOS | 13.0+ (Ventura) | Apple Silicon (M1/M2/M3/M4) |
| RAM | 8 GiB | 16 GiB recommended |
| CPU | 4 cores | Apple Silicon default |
| Disk | 10 GB free | For container images |
| Internet | Required | To pull Helm charts and images |
| Homebrew | Latest | Package manager |

### Installing Homebrew (if not present)

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

After installation, restart your terminal or run:

```bash
eval "$(/opt/homebrew/bin/brew shellenv)"
```

---

## 2. OrbStack Installation

OrbStack is a lightweight Docker and Kubernetes runtime for macOS. It uses significantly fewer resources than Docker Desktop.

### 2.1 Install via Homebrew

```bash
brew install --cask orbstack
```

### 2.2 First Launch

1. Open OrbStack from **Spotlight** or **Launchpad**
2. Accept the license agreement
3. OrbStack will start automatically (you'll see the OrbStack icon in the menu bar)

### 2.3 Enabling Kubernetes

Kubernetes is enabled by default in OrbStack. If it's not active:

**Method 1 — GUI:**
1. Click the OrbStack icon in the menu bar
2. Go to **Settings → Kubernetes**
3. Toggle **Enable Kubernetes** on

**Method 2 — Terminal:**

```bash
orb start k8s
```

### 2.4 Verifying Kubernetes Started

```bash
# kubectl comes bundled with OrbStack
kubectl --context orbstack get nodes
```

Expected output:

```
NAME       STATUS   ROLES                  AGE   VERSION
orbstack   Ready    control-plane,master   1m    v1.31.x
```

> **Note**: It may take 30-60 seconds for the node to reach `Ready` status. If you see `NotReady`, wait a moment.

---

## 3. Kubernetes Verification

To verify the cluster is healthy:

```bash
# Check that the active context is orbstack
kubectl config current-context
# → orbstack

# API server health check
kubectl get --raw /healthz
# → ok

# Check system pods
kubectl get pods -n kube-system
```

All system pods (`coredns`, `kube-proxy`, etc.) should be in `Running` state.

### DNS Test

OrbStack provides automatic DNS resolution for the `*.k8s.orb.local` domain:

```bash
nslookup test.k8s.orb.local
```

This command should return an IP address. This allows you to use `*.k8s.orb.local` subdomains in your ingress definitions.

---

## 4. CLI Tools Installation

OrbStack comes with `kubectl` and `kustomize`. You'll additionally need the following tools:

```bash
# Helm — Kubernetes package manager
brew install helm

# kubeseal — Sealed Secrets encryption tool
brew install kubeseal

# kubeconform — Manifest validation tool (optional)
brew install kubeconform

# shellcheck — Shell script linter (optional)
brew install shellcheck
```

### Verifying Installation

```bash
kubectl version --client --short 2>/dev/null || kubectl version --client
helm version --short
kustomize version
kubeseal --version
```

All commands should return version information.

---

## 5. Cloning the Project

```bash
git clone https://github.com/hbasria/specops-orbstack-argocd.git
cd specops-orbstack-argocd
```

### Project Structure

```
├── scripts/
│   ├── bootstrap.sh              # Main setup script
│   └── prerequisites.sh          # Tool check & installation
├── argocd/
│   ├── applications/             # ArgoCD Application definitions
│   ├── helm-values/              # Helm values for each component
│   └── projects/                 # ArgoCD AppProject definition
├── kubernetes/
│   ├── cluster-config/           # Namespace and ClusterIssuer definitions
│   ├── namespace-template/       # Reusable project namespace template
│   └── apps/sample-app/          # Sample application
├── validation/
│   ├── pre-deploy/               # Pre-deployment validation
│   └── post-deploy/              # Post-deployment validation
└── docs/                         # Documentation
```

---

## 6. ArgoCD Bootstrap

The bootstrap script runs in 6 phases and is **idempotent** — it's safe to re-run at any time.

### 6.1 Running Bootstrap

```bash
./scripts/bootstrap.sh
```

### 6.2 Bootstrap Phases

The script performs the following operations in sequence:

| Phase | Operation | Description |
|-------|-----------|-------------|
| 1/6 | Prerequisites | Checks for OrbStack, kubectl, helm, kustomize, kubeseal |
| 2/6 | Cluster Check | Node Ready, API Server /healthz, CoreDNS checks |
| 3/6 | ArgoCD Install | Installs ArgoCD 3.1.9 via Helm into the `argocd` namespace |
| 4/6 | AppProject | Creates the `infrastructure` AppProject |
| 5/6 | App-of-Apps | Applies the root Application and waits for sync |
| 6/6 | Validation | Runs ArgoCD, component, and ingress validations |

### 6.3 Bootstrap Options

```bash
# Standard installation
./scripts/bootstrap.sh

# Skip prerequisites check (faster re-runs)
./scripts/bootstrap.sh --skip-prereq

# Dry run (nothing is applied, validation only)
./scripts/bootstrap.sh --dry-run

# Verbose output (for debugging)
./scripts/bootstrap.sh --verbose
```

### 6.4 After Bootstrap

When the script completes successfully, you'll see:

```
============================================================
Bootstrap complete! Cluster is ready for application deployment.

ArgoCD UI:  https://argocd.k8s.orb.local
  Username: admin
  Password: kubectl -n argocd get secret argocd-initial-admin-secret ...

Grafana:    https://grafana.k8s.orb.local
  Username: admin
  Password: admin

Time elapsed: Xm Ys
============================================================
```

### 6.5 Components Deployed by ArgoCD

After bootstrap, ArgoCD automatically deploys the following components in sync-wave order:

| Sync Wave | Component | Namespace | Helm Chart | Purpose |
|-----------|-----------|-----------|------------|---------|
| 0 | cert-manager | cert-manager | v1.19.3 | TLS certificate management |
| 1 | ingress-nginx | ingress-nginx | v4.14.3 | HTTP/HTTPS routing |
| 1 | sealed-secrets | sealed-secrets | v2.18.0 | Git-safe secret encryption |
| 2 | kube-prometheus-stack | monitoring | v81.5.2 | Prometheus + Grafana monitoring |
| 3 | namespace-templates | sample-app | Kustomize | Namespace template |

> Components may take 3-5 minutes to fully sync. Monitor progress with `kubectl -n argocd get applications`.

---

## 7. Installation Verification

### 7.1 ArgoCD Application Status

```bash
kubectl -n argocd get applications
```

Expected output — all applications should show `Synced` and `Healthy`:

```
NAME                    SYNC STATUS   HEALTH STATUS
root-app-of-apps        Synced        Healthy
ingress-nginx           Synced        Healthy
cert-manager            Synced        Healthy
sealed-secrets          Synced        Healthy
kube-prometheus-stack   Synced        Healthy
namespace-templates     Synced        Healthy
```

### 7.2 Validation Scripts

The project includes ready-made validation scripts for each stage:

```bash
# Cluster health check
./validation/pre-deploy/check-cluster.sh

# ArgoCD health check
./validation/post-deploy/check-argocd.sh

# All infrastructure components check
./validation/post-deploy/check-components.sh

# Ingress routing check
./validation/post-deploy/check-ingress.sh

# Manifest validation (offline, no cluster needed)
./validation/pre-deploy/validate-manifests.sh
```

### 7.3 Pod Status Check

```bash
# Check pods across all namespaces
for ns in argocd ingress-nginx cert-manager sealed-secrets monitoring; do
  echo "=== $ns ==="
  kubectl get pods -n "$ns"
  echo ""
done
```

All pods should be in `Running` or `Completed` state.

---

## 8. Accessing Services

### 8.1 ArgoCD UI

```bash
# Open in browser
open https://argocd.k8s.orb.local
```

| Field | Value |
|-------|-------|
| URL | `https://argocd.k8s.orb.local` |
| Username | `admin` |
| Password | Retrieved with the command below |

```bash
# Get the admin password
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d && echo
```

> **Note**: Since we use a self-signed certificate, your browser will show a security warning. Click "Advanced → Proceed" to continue.

**If ingress is not ready yet** (ingress-nginx hasn't synced), use port-forward:

```bash
kubectl -n argocd port-forward svc/argocd-server 8080:443
open https://localhost:8080
```

### 8.2 Grafana

```bash
open https://grafana.k8s.orb.local
```

| Field | Value |
|-------|-------|
| URL | `https://grafana.k8s.orb.local` |
| Username | `admin` |
| Password | `admin` |

You'll be prompted to change the password on first login — for local development you can click "Skip".

**Port-forward alternative:**

```bash
kubectl -n monitoring port-forward svc/prometheus-grafana 3000:80
open http://localhost:3000
```

### 8.3 Sample Application

After bootstrap, once namespace-templates has synced:

```bash
open https://sample.k8s.orb.local
```

You should see the nginx welcome page.

---

## 9. Common Issues and Solutions

### 9.1 OrbStack / Kubernetes Issues

#### `kubectl: connection refused` or `Unable to connect to the server`

**Cause**: OrbStack Kubernetes is not running.

```bash
# Check OrbStack status
orb status

# Start Kubernetes
orb start k8s

# If OrbStack is completely stopped
orb start
```

#### Node status is `NotReady`

**Cause**: Kubernetes is still starting up. This typically takes 30-60 seconds.

```bash
# Wait and check again
kubectl --context orbstack wait --for=condition=Ready node --all --timeout=120s
```

If it stays `NotReady` for more than 2 minutes:

```bash
# Restart Kubernetes
orb restart k8s
```

#### kubectl is using a different context (Docker Desktop, minikube, etc.)

**Cause**: The active context is not `orbstack`.

```bash
# Check current context
kubectl config current-context

# Switch to orbstack context
kubectl config use-context orbstack

# Verify
kubectl get nodes
```

#### Kubernetes not working after OrbStack update

```bash
# Reset Kubernetes
orb delete k8s
orb start k8s

# Re-run bootstrap
./scripts/bootstrap.sh
```

---

### 9.2 ArgoCD Issues

#### `Error: INSTALLATION FAILED: cannot re-use a name that is still in use` during Helm install

**Cause**: Remnants from a previous installation.

```bash
# Uninstall and reinstall
helm uninstall argocd -n argocd
./scripts/bootstrap.sh
```

#### ArgoCD Application stuck in `OutOfSync`

**Cause 1**: Git repo URL is wrong or unreachable.

```bash
# Check the repo URL in the Application
kubectl -n argocd get app <app-name> -o jsonpath='{.spec.source.repoURL}'

# If the repo URL is wrong, update the Application YAML and re-apply
```

**Cause 2**: ArgoCD hasn't completed its sync cycle yet.

```bash
# Trigger a manual sync
kubectl -n argocd patch app <app-name> --type merge -p '{"operation":{"sync":{}}}'

# Or sync all applications (requires ArgoCD CLI)
# brew install argocd
# argocd app sync --all
```

#### ArgoCD Application stuck in `Progressing`

**Cause**: A deployment rollout can't complete (usually due to insufficient resources or image pull errors).

```bash
# Inspect detailed status
kubectl -n argocd get app <app-name> -o yaml | grep -A 30 'status:'

# Check pods in the target namespace
kubectl get pods -n <target-namespace>
kubectl describe pod <pod-name> -n <target-namespace>

# Force a hard refresh
kubectl -n argocd patch app <app-name> --type merge \
  -p '{"metadata":{"annotations":{"argocd.argoproj.io/refresh":"hard"}}}'
```

#### ArgoCD admin password not found

**Cause**: The secret was deleted or ArgoCD hasn't created it yet.

```bash
# Check if the secret exists
kubectl -n argocd get secret argocd-initial-admin-secret

# If it doesn't exist, verify ArgoCD pods are running
kubectl -n argocd get pods

# If pods are running but the secret is missing, reset the password
kubectl -n argocd patch secret argocd-secret -p \
  '{"stringData":{"admin.password":"","admin.passwordMtime":""}}'
kubectl -n argocd rollout restart deployment argocd-server
```

---

### 9.3 Ingress / DNS Issues

#### `*.k8s.orb.local` addresses not resolving

**Cause**: OrbStack DNS service is not running.

```bash
# Test DNS resolution
nslookup argocd.k8s.orb.local

# Restart OrbStack
orb restart

# Flush macOS DNS cache
sudo dscacheutil -flushcache
sudo killall -HUP mDNSResponder
```

#### Ingress returning 404

**Cause 1**: ingress-nginx controller is not ready yet.

```bash
# Check controller pod status
kubectl -n ingress-nginx get pods

# Check LoadBalancer service
kubectl -n ingress-nginx get svc
```

**Cause 2**: `ingressClassName` is missing from the Ingress resource.

```bash
# List all ingress resources
kubectl get ingress -A

# View details of a specific ingress
kubectl describe ingress <ingress-name> -n <namespace>
```

**Cause 3**: IngressClass is not defined.

```bash
# Check IngressClass
kubectl get ingressclass
# "nginx" ingressclass should be listed
```

#### HTTPS certificate is invalid or not being issued

**Cause**: cert-manager or ClusterIssuer is not ready.

```bash
# Check cert-manager pods
kubectl -n cert-manager get pods

# Check ClusterIssuer status
kubectl get clusterissuer
# selfsigned-issuer and local-ca-issuer should show "True"

# Check Certificate status
kubectl -n cert-manager get certificate local-ca
# Ready: True expected

# If ClusterIssuer is not Ready, check cert-manager logs
kubectl -n cert-manager logs -l app.kubernetes.io/name=cert-manager --tail=30
```

---

### 9.4 Monitoring Issues

#### kube-prometheus-stack pods not starting

**Cause 1**: CRD conflict (leftover from a previous installation).

```bash
# Check CRDs
kubectl get crd | grep monitoring.coreos.com

# Sync with ServerSideApply
kubectl -n argocd patch app kube-prometheus-stack --type merge \
  -p '{"spec":{"syncPolicy":{"syncOptions":["ServerSideApply=true"]}}}'
```

**Cause 2**: Insufficient resources.

```bash
# Check node resource usage
kubectl top nodes
kubectl top pods -n monitoring --sort-by=memory

# If the machine doesn't have enough resources, lower resource limits in values.yaml
```

#### Grafana stuck in `Pending` state

**Cause**: PVC (Persistent Volume Claim) issue. Persistence should be disabled for local development.

```bash
# Check Grafana pod status
kubectl describe pod -n monitoring -l app.kubernetes.io/name=grafana

# Delete PVCs if they exist
kubectl -n monitoring delete pvc -l app.kubernetes.io/name=grafana
```

Ensure `persistence.enabled: false` is set in `argocd/helm-values/kube-prometheus-stack/values.yaml`.

#### Prometheus scrape targets are empty

```bash
# Access Prometheus via port-forward
kubectl -n monitoring port-forward svc/prometheus-prometheus 9090:9090 &

# Check the number of targets
curl -s http://localhost:9090/api/v1/targets | python3 -m json.tool | grep -c '"health"'

# Stop port-forward
kill %1
```

---

### 9.5 Sealed Secrets Issues

#### `kubeseal: error: cannot fetch certificate`

**Cause**: Sealed Secrets controller is not running or wrong namespace/name is being used.

```bash
# Check controller pod status
kubectl -n sealed-secrets get pods

# Try with the correct controller name and namespace
kubeseal --controller-name sealed-secrets \
  --controller-namespace sealed-secrets \
  --fetch-cert
```

#### Sealed Secret applied but Secret is not created

**Cause**: The SealedSecret was encrypted for a different cluster (each cluster has its own unique key).

```bash
# Check controller logs
kubectl -n sealed-secrets logs -l app.kubernetes.io/name=sealed-secrets --tail=20

# If the cluster has been reset, re-encrypt all SealedSecrets with the new key
kubeseal --controller-namespace sealed-secrets --fetch-cert > /tmp/cert.pem
# Then re-encrypt each secret using --cert /tmp/cert.pem
```

---

### 9.6 General Issues

#### Bootstrap takes longer than 10 minutes

**Possible causes:**
- Slow internet connection (image pull time)
- Insufficient system resources
- Too many background applications running

```bash
# Check which pods are pulling images
kubectl get events --all-namespaces --sort-by='.lastTimestamp' | grep -i pull

# Check resource usage
kubectl top nodes
```

#### I want to reinstall everything (clean start)

```bash
# Method 1: Remove ArgoCD only
helm uninstall argocd -n argocd
kubectl delete namespace argocd ingress-nginx cert-manager sealed-secrets monitoring sample-app
./scripts/bootstrap.sh

# Method 2: Reset the entire cluster (cleanest approach)
orb delete k8s
orb start k8s
kubectl --context orbstack wait --for=condition=Ready node --all --timeout=120s
./scripts/bootstrap.sh
```

#### `helm upgrade` fails with "another operation is in progress"

**Cause**: A previous Helm operation was interrupted.

```bash
# Check pending releases
helm list -n argocd --all

# Roll back the stuck release
helm rollback argocd -n argocd

# Or clean up corrupted secrets
kubectl -n argocd delete secret -l owner=helm,status=pending-install
kubectl -n argocd delete secret -l owner=helm,status=pending-upgrade
```

---

## Quick Reference

```bash
# ArgoCD admin password
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d && echo

# List all ArgoCD applications
kubectl -n argocd get applications

# List all pods by namespace
kubectl get pods -A | grep -v kube-system

# Full cluster reset
orb delete k8s && orb start k8s && ./scripts/bootstrap.sh
```
