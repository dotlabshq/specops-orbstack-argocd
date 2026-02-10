# Contract: Bootstrap Script (`scripts/bootstrap.sh`)

**Spec**: [../spec.md](../spec.md) | **Plan**: [../plan.md](../plan.md) | **Date**: 2026-02-10

---

## Purpose

Idempotent script that bootstraps a local Kubernetes cluster from zero to a fully functional ArgoCD-managed platform. Safe to re-run at any point — it validates current state before applying changes.

## Interface

```bash
# Usage
./scripts/bootstrap.sh [--skip-prereq] [--dry-run] [--verbose]

# Options
#   --skip-prereq   Skip prerequisites check (OrbStack, kubectl, helm, etc.)
#   --dry-run       Validate manifests only, do not apply
#   --verbose       Enable debug output (set -x)

# Exit codes
#   0   Success — all phases completed
#   1   Prerequisites missing (OrbStack not running, tools not found)
#   2   Cluster not ready (kubectl cannot reach cluster)
#   3   ArgoCD installation failed
#   4   App-of-Apps apply failed
#   5   Post-deploy validation failed (components not healthy within timeout)
```

## Phases (Sequential)

### Phase 1: Prerequisites Check

| Check | Command | Pass Condition |
|-------|---------|----------------|
| OrbStack running | `orb status` or `orbctl status` | Exit 0, output contains "running" |
| Kubernetes enabled | `kubectl config get-contexts \| grep orbstack` | Context `orbstack` exists |
| kubectl reachable | `kubectl --context orbstack cluster-info` | Exit 0 |
| Helm installed | `helm version --short` | Exit 0, version ≥ 3.16 |
| kubeseal installed | `kubeseal --version` | Exit 0 |
| kubeconform installed | `kubeconform -v` | Exit 0 |

**On failure**: Print missing tool and installation instructions, exit 1.

### Phase 2: Cluster Readiness

| Check | Command | Pass Condition |
|-------|---------|----------------|
| Context set | `kubectl config use-context orbstack` | Exit 0 |
| Nodes ready | `kubectl get nodes -o jsonpath='{.items[*].status.conditions[?(@.type=="Ready")].status}'` | All "True" |
| CoreDNS running | `kubectl -n kube-system get deploy coredns -o jsonpath='{.status.readyReplicas}'` | ≥ 1 |
| API server healthy | `kubectl get --raw /healthz` | "ok" |

**On failure**: Print diagnostic info, exit 2.

### Phase 3: ArgoCD Installation (Helm)

```bash
# Add repo (idempotent)
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update argo

# Create namespace (idempotent)
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -

# Install or upgrade ArgoCD
helm upgrade --install argocd argo/argo-cd \
  --namespace argocd \
  --version 9.0.1 \
  --values argocd/helm-values/argocd/values.yaml \
  --wait \
  --timeout 5m
```

**Post-install validation**:
- `kubectl -n argocd rollout status deployment/argocd-server --timeout=120s`
- `kubectl -n argocd rollout status deployment/argocd-repo-server --timeout=120s`
- `kubectl -n argocd rollout status deployment/argocd-application-controller --timeout=120s` (or StatefulSet)

**On failure**: Print `kubectl -n argocd get pods`, exit 3.

### Phase 4: ArgoCD AppProject

```bash
kubectl apply -f argocd/projects/infrastructure.yaml
```

**Validation**: `kubectl -n argocd get appproject infrastructure`

### Phase 5: App-of-Apps Apply

```bash
kubectl apply -f argocd/applications/root-app-of-apps.yaml
```

**Validation**: Wait for root Application to become `Healthy`/`Synced`:
```bash
# Poll every 10s, timeout 180s
kubectl -n argocd get application root-app-of-apps \
  -o jsonpath='{.status.sync.status}' | grep -q 'Synced'
kubectl -n argocd get application root-app-of-apps \
  -o jsonpath='{.status.health.status}' | grep -q 'Healthy'
```

**On failure**: Print `kubectl -n argocd get applications`, exit 4.

### Phase 6: Post-Deploy Validation

| Check | Timeout | Pass Condition |
|-------|---------|----------------|
| All ArgoCD apps synced | 300s | Every Application `.status.sync.status == Synced` |
| All ArgoCD apps healthy | 300s | Every Application `.status.health.status == Healthy` |
| ingress-nginx pods running | 120s | `kubectl -n ingress-nginx get pods` all Running/Ready |
| cert-manager pods running | 120s | `kubectl -n cert-manager get pods` all Running/Ready |
| sealed-secrets pods running | 120s | `kubectl -n sealed-secrets get pods` all Running/Ready |
| kube-prometheus-stack pods | 120s | `kubectl -n monitoring get pods` (prometheus, grafana, operator) |
| ClusterIssuer ready | 60s | `kubectl get clusterissuer local-ca-issuer -o jsonpath='{.status.conditions[0].status}'` == "True" |
| ArgoCD UI reachable | 30s | `curl -sk https://argocd.k8s.orb.local` returns HTTP 200 |
| Grafana reachable | 30s | `curl -sk https://grafana.k8s.orb.local` returns HTTP 200/302 |

**On failure**: Print failed checks and pod statuses, exit 5.

## Idempotency Contract

| Resource | Behavior on Re-run |
|----------|-------------------|
| Helm repos | `helm repo add` is idempotent |
| Namespaces | `--dry-run=client -o yaml \| kubectl apply -f -` is idempotent |
| Helm release | `helm upgrade --install` is idempotent |
| AppProject | `kubectl apply` is idempotent |
| Root Application | `kubectl apply` is idempotent |
| Child Applications | ArgoCD manages; re-apply root is safe |

## Output Format

```text
[INFO] Phase 1/6: Checking prerequisites...
[OK]   OrbStack running (v16.x)
[OK]   kubectl context: orbstack
[OK]   Helm v3.16.x
[OK]   kubeseal v0.34.x
[OK]   kubeconform v0.17.x

[INFO] Phase 2/6: Verifying cluster readiness...
[OK]   Node orbstack: Ready
[OK]   CoreDNS: 1 replica ready
[OK]   API server: healthy

[INFO] Phase 3/6: Installing ArgoCD 3.1.9 (chart 9.0.1)...
[OK]   ArgoCD installed/upgraded in namespace argocd
[OK]   argocd-server: Ready
[OK]   argocd-repo-server: Ready
[OK]   argocd-application-controller: Ready

[INFO] Phase 4/6: Applying ArgoCD AppProject...
[OK]   AppProject 'infrastructure' created

[INFO] Phase 5/6: Applying App-of-Apps...
[OK]   root-app-of-apps: Synced, Healthy

[INFO] Phase 6/6: Validating infrastructure components...
[OK]   ingress-nginx: Synced, Healthy (3 pods)
[OK]   cert-manager: Synced, Healthy (3 pods)
[OK]   sealed-secrets: Synced, Healthy (1 pod)
[OK]   kube-prometheus-stack: Synced, Healthy (6 pods)
[OK]   ClusterIssuer local-ca-issuer: Ready
[OK]   ArgoCD UI: https://argocd.k8s.orb.local ✓
[OK]   Grafana: https://grafana.k8s.orb.local ✓

============================================================
Bootstrap complete! Cluster is ready for application deployment.

ArgoCD UI:  https://argocd.k8s.orb.local
  Username: admin
  Password: kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d

Grafana:    https://grafana.k8s.orb.local
  Username: admin
  Password: admin

Time elapsed: 4m 32s
============================================================
```

## Dependencies

- `scripts/prerequisites.sh` — called by Phase 1 unless `--skip-prereq`
- `argocd/helm-values/argocd/values.yaml` — Helm values for ArgoCD
- `argocd/projects/infrastructure.yaml` — AppProject manifest
- `argocd/applications/root-app-of-apps.yaml` — Root Application manifest
- All child Application manifests in `argocd/applications/`
- All Helm values in `argocd/helm-values/*/values.yaml`

## Error Handling

- Each phase validates before proceeding to next
- Failed phases print diagnostic output (pod status, events, logs)
- Script is safe to re-run after fixing the issue
- `--dry-run` mode validates all manifests without applying (useful for CI)
