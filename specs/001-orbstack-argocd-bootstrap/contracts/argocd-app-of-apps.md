# Contract: ArgoCD App-of-Apps Structure

**Spec**: [../spec.md](../spec.md) | **Plan**: [../plan.md](../plan.md) | **Date**: 2026-02-10

---

## Purpose

Define the ArgoCD Application hierarchy that manages all infrastructure components via GitOps. Uses the App-of-Apps pattern: a single root Application deploys child Application manifests from a Git directory.

## Architecture

```text
Root Application (root-app-of-apps)
├── ingress-nginx          (Helm → ingress-nginx chart 4.14.3)
├── cert-manager           (Helm → cert-manager chart 1.19.3)
├── sealed-secrets         (Helm → sealed-secrets chart 2.18.0)
├── kube-prometheus-stack   (Helm → kube-prometheus-stack chart 81.5.2)
└── namespace-templates    (Kustomize → kubernetes/namespace-template)
```

## Root Application Contract

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: root-app-of-apps
  namespace: argocd
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  project: infrastructure
  source:
    repoURL: <this-repository-url>
    targetRevision: HEAD
    path: argocd/applications
    directory:
      recurse: false
  destination:
    server: https://kubernetes.default.svc
    namespace: argocd
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
```

### Root Application Rules

| Rule | Value | Rationale |
|------|-------|-----------|
| Source type | Plain directory | Simplest; no kustomization.yaml or Chart.yaml needed |
| `directory.recurse` | `false` | Only deploy top-level YAML in `argocd/applications/` |
| `syncPolicy.automated.prune` | `true` | Remove child apps when YAML is deleted from Git |
| `syncPolicy.automated.selfHeal` | `true` | Revert manual changes to child Applications |
| `project` | `infrastructure` | Uses the infrastructure AppProject for RBAC |
| `namespace` | `argocd` | All Application CRs live in the argocd namespace |
| `destination.namespace` | `argocd` | Child Application CRs are created in argocd namespace |

## AppProject Contract

```yaml
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: infrastructure
  namespace: argocd
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  description: Infrastructure components managed by App-of-Apps
  sourceRepos:
    - <this-repository-url>
    - https://argoproj.github.io/argo-helm
    - https://kubernetes.github.io/ingress-nginx
    - https://charts.jetstack.io
    - https://bitnami-labs.github.io/sealed-secrets
    - https://prometheus-community.github.io/helm-charts
  destinations:
    - namespace: '*'
      server: https://kubernetes.default.svc
  clusterResourceWhitelist:
    - group: '*'
      kind: '*'
  namespaceResourceWhitelist:
    - group: '*'
      kind: '*'
```

### AppProject Rules

| Rule | Value | Rationale |
|------|-------|-----------|
| `sourceRepos` | All Helm chart repos + this repo | Restrict accepted sources |
| `destinations` | All namespaces on local cluster | Infrastructure needs multiple namespaces |
| `clusterResourceWhitelist` | All | ClusterIssuers, IngressClasses, CRDs need cluster-scope |

## Child Application Contract: Helm Type

All Helm-based child Applications follow this template:

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: <component-name>
  namespace: argocd
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  project: infrastructure
  sources:
    # Source 1: Helm chart
    - repoURL: <helm-repo-url>
      chart: <chart-name>
      targetRevision: <pinned-chart-version>
      helm:
        releaseName: <release-name>
        valueFiles:
          - $values/argocd/helm-values/<component-name>/values.yaml
    # Source 2: Git repo for values files
    - repoURL: <this-repository-url>
      targetRevision: HEAD
      ref: values
  destination:
    server: https://kubernetes.default.svc
    namespace: <target-namespace>
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
      - ServerSideApply=true
```

### Multi-Source Pattern

| Field | Purpose |
|-------|---------|
| `sources[0]` | Helm chart from upstream registry, pinned version |
| `sources[0].helm.valueFiles` | Reference to values in Git via `$values` ref |
| `sources[1]` | Git repo providing the `$values` ref alias |
| `sources[1].ref: values` | Named reference used by `$values/...` path |

This pattern keeps Helm values in Git while pulling charts from upstream registries. Changes to values files trigger ArgoCD sync automatically.

## Child Applications: Component Details

### ingress-nginx

| Field | Value |
|-------|-------|
| `name` | `ingress-nginx` |
| `chart` | `ingress-nginx` |
| `repoURL` | `https://kubernetes.github.io/ingress-nginx` |
| `targetRevision` | `4.14.3` |
| `namespace` | `ingress-nginx` |
| `releaseName` | `ingress-nginx` |

### cert-manager

| Field | Value |
|-------|-------|
| `name` | `cert-manager` |
| `chart` | `cert-manager` |
| `repoURL` | `https://charts.jetstack.io` |
| `targetRevision` | `1.19.3` |
| `namespace` | `cert-manager` |
| `releaseName` | `cert-manager` |

**Extra syncOption**: `ServerSideApply=true` (required for CRDs)

**Helm values requirement**: `crds.enabled: true` and `crds.keep: true`

### sealed-secrets

| Field | Value |
|-------|-------|
| `name` | `sealed-secrets` |
| `chart` | `sealed-secrets` |
| `repoURL` | `https://bitnami-labs.github.io/sealed-secrets` |
| `targetRevision` | `2.18.0` |
| `namespace` | `sealed-secrets` |
| `releaseName` | `sealed-secrets` |

### kube-prometheus-stack

| Field | Value |
|-------|-------|
| `name` | `kube-prometheus-stack` |
| `chart` | `kube-prometheus-stack` |
| `repoURL` | `https://prometheus-community.github.io/helm-charts` |
| `targetRevision` | `81.5.2` |
| `namespace` | `monitoring` |
| `releaseName` | `prometheus` |

**Extra syncOption**: `ServerSideApply=true` (required for large CRDs like PrometheusRule)

**Note**: `fullnameOverride: prometheus` in values to keep resource names predictable.

### namespace-templates (Kustomize)

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: namespace-templates
  namespace: argocd
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  project: infrastructure
  source:
    repoURL: <this-repository-url>
    targetRevision: HEAD
    path: kubernetes/namespace-template/overlays/local
  destination:
    server: https://kubernetes.default.svc
    namespace: default
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
```

| Field | Value | Note |
|-------|-------|------|
| Source type | Kustomize (auto-detected by `kustomization.yaml`) | No chart, no Helm |
| `path` | `kubernetes/namespace-template/overlays/local` | Points to overlay directory |
| `namespace` | `default` | Template generates namespaces; destination is irrelevant |

## Sync Order & Dependencies

ArgoCD does NOT guarantee ordering between child Applications. Dependencies are handled by:

1. **Sync waves** (ArgoCD annotation):
   ```yaml
   metadata:
     annotations:
       argocd.argoproj.io/sync-wave: "1"
   ```

2. **Recommended wave ordering**:

   | Wave | Component | Rationale |
   |------|-----------|-----------|
   | 0 | cert-manager | CRDs must exist before ClusterIssuers |
   | 1 | ingress-nginx | Ingress controller must exist before ingress resources |
   | 1 | sealed-secrets | Independent, can deploy in parallel |
   | 2 | kube-prometheus-stack | Needs CRDs from cert-manager for ServiceMonitors |
   | 3 | namespace-templates | Needs all infrastructure ready |

3. **Health checks**: ArgoCD waits for each wave's resources to be `Healthy` before proceeding to the next wave.

## Helm Values Contract

All Helm values files live in `argocd/helm-values/<component>/values.yaml`.

### Required Values per Component

| Component | Required Values |
|-----------|----------------|
| ArgoCD | `configs.params.server.insecure: true`, ingress config for `argocd.k8s.orb.local` |
| ingress-nginx | `controller.service.type: LoadBalancer`, `controller.watchIngressWithoutClass: true` |
| cert-manager | `crds.enabled: true`, `crds.keep: true` |
| sealed-secrets | Minimal — defaults are sufficient for local dev |
| kube-prometheus-stack | Resource limits (see research.md Topic 5), disabled components, Grafana ingress |

## Validation Criteria

| Check | Command | Expected |
|-------|---------|----------|
| All apps exist | `kubectl -n argocd get applications` | 6 Applications (root + 5 children) |
| All apps synced | `kubectl -n argocd get applications -o jsonpath='{.items[*].status.sync.status}'` | All `Synced` |
| All apps healthy | `kubectl -n argocd get applications -o jsonpath='{.items[*].status.health.status}'` | All `Healthy` |
| AppProject exists | `kubectl -n argocd get appproject infrastructure` | Found |
| No degraded apps | `kubectl -n argocd get applications -o json \| jq '.items[] \| select(.status.health.status != "Healthy")'` | Empty |
