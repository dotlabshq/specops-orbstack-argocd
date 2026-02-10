# specops-orbstack-argocd Infrastructure Guidelines

Auto-generated from all feature plans. Last updated: 2026-02-10

> **Reference**: See `/memory/constitution.md` for deployment strategy, Helm/Kustomize patterns, and standard components.

## Active Technologies

- **Kubernetes**: OrbStack K8s 1.31.x (macOS ARM, single-node, Flannel CNI)
- **GitOps**: ArgoCD 3.1.9 (Helm chart argo-cd 9.0.1)
- **Package Manager**: Helm 3.16.x
- **Overlays**: Kustomize 5.5.x
- **Ingress**: ingress-nginx 4.14.3
- **TLS**: cert-manager 1.19.3 (SelfSigned → CA ClusterIssuer `local-ca-issuer`)
- **Secrets**: Sealed Secrets 2.18.0 (kubeseal)
- **Monitoring**: kube-prometheus-stack 81.5.2
- **DNS**: `*.k8s.orb.local` (OrbStack wildcard, automatic)
- **kubectl context**: `orbstack`

## Project Structure

```text
scripts/
├── bootstrap.sh              # Idempotent cluster bootstrap
└── prerequisites.sh           # Tool checks/installs

argocd/
├── projects/                  # ArgoCD AppProjects
├── applications/              # App-of-Apps (root + child Application YAMLs)
└── helm-values/               # Per-component Helm values

kubernetes/
├── cluster-config/            # Namespaces, cert-manager issuers, policies
├── namespace-template/        # Reusable base/overlay namespace template
└── apps/                      # Sample/validation applications

validation/
├── pre-deploy/                # Cluster checks, manifest validation
└── post-deploy/               # ArgoCD health, component status, ingress

docs/
├── architecture.md
└── runbook.md
```

## Commands

```bash
# Bootstrap cluster
./scripts/bootstrap.sh

# Validate manifests pre-deploy
./validation/pre-deploy/validate-manifests.sh

# Check cluster health post-deploy
./validation/post-deploy/check-argocd.sh
./validation/post-deploy/check-components.sh

# Reset cluster
orb delete k8s && orb start k8s && ./scripts/bootstrap.sh
```

## Code Style

- **Helm values**: YAML, minimal overrides from upstream defaults
- **Kustomize**: base/overlay pattern with patches/ directory
- **Shell scripts**: bash, `set -euo pipefail`, shellcheck-clean, colored output
- **ArgoCD Applications**: `argoproj.io/v1alpha1`, multi-source for Helm+Git values
- **Chart versions**: Always pinned (no floating/latest)
- **NetworkPolicies**: Defined for portability (Flannel does NOT enforce on OrbStack)

## Key Decisions

- App-of-Apps pattern: plain directory source (no kustomization.yaml for root app)
- Sync waves: cert-manager(0) → ingress-nginx,sealed-secrets(1) → monitoring(2) → namespace-templates(3)
- Two-tier TLS: SelfSigned ClusterIssuer → CA Certificate (isCA:true) → CA ClusterIssuer
- Monitoring: ~75% resource reduction from defaults (230m CPU / 528Mi RAM total)
- DNS: `*.k8s.orb.local` — NOT `*.orb.local`

## Recent Changes

- 001-orbstack-argocd-bootstrap: ArgoCD 3.1.x bootstrap with App-of-Apps

<!-- MANUAL ADDITIONS START -->
<!-- MANUAL ADDITIONS END -->