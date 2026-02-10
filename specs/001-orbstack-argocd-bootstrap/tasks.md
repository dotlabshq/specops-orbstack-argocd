# Tasks: OrbStack Kubernetes & ArgoCD Bootstrap

**Input**: Design documents from `/specs/001-orbstack-argocd-bootstrap/`
**Prerequisites**: plan.md (required), spec.md (required), research.md, contracts/, quickstart.md

**Organization**: Tasks are grouped by infrastructure scenario to enable independent deployment and validation of each scenario.

## Format: `[ID] [P?] [Scenario?] Description`

- **[P]**: Can run in parallel (different resources, no dependencies)
- **[Scenario]**: Which infrastructure scenario this task belongs to (IS1, IS2, IS3, IS4)
- Exact file paths included for every task

---

## Phase 1: Setup (Project Structure & Configuration)

**Purpose**: Create the project directory structure, .gitignore, and initial configuration files

- [x] T001 Create project directory structure per plan.md (scripts/, argocd/projects/, argocd/applications/, argocd/helm-values/, kubernetes/cluster-config/, kubernetes/namespace-template/, kubernetes/apps/, validation/pre-deploy/, validation/post-deploy/, docs/)
- [x] T002 Create .gitignore with Kubernetes/Helm exclusions (*.tfstate, .DS_Store, *.swp, charts/, etc.) at .gitignore

---

## Phase 2: Foundational (Blocking Prerequisites for All Scenarios)

**Purpose**: Core ArgoCD configuration files that MUST exist before any infrastructure scenario can deploy

**⚠️ CRITICAL**: IS2 (ArgoCD bootstrap) cannot run without these files. IS3/IS4 depend on IS2.

- [x] T003 Create ArgoCD Helm values with server.insecure, ingress for argocd.k8s.orb.local, and resource limits in argocd/helm-values/argocd/values.yaml
- [x] T004 Create ArgoCD AppProject for infrastructure components in argocd/projects/infrastructure.yaml

**Checkpoint**: Foundation ready — ArgoCD bootstrap (IS2) can now proceed

---

## Phase 3: Infrastructure Scenario 1 — OrbStack Kubernetes Verification & CLI Tools (Priority: P1) 🎯 MVP

**Goal**: Verify OrbStack is installed and running, all CLI tools available, cluster is healthy and accessible via kubectl context `orbstack`

**Independent Validation**: Run `kubectl --context orbstack get nodes` → node `Ready`. Run each CLI tool with `--version`. Run `kubectl get pods -n kube-system` → all `Running`.

- [x] T005 [IS1] Create prerequisites check script (OrbStack, kubectl, helm, kustomize, kubeseal, kubeconform detection and Homebrew install) in scripts/prerequisites.sh
- [x] T006 [IS1] Create cluster readiness validation script (node Ready, CoreDNS running, API server /healthz) in validation/pre-deploy/check-cluster.sh

**Checkpoint**: OrbStack cluster verified and CLI tools installed — ArgoCD installation can proceed

---

## Phase 4: Infrastructure Scenario 2 — ArgoCD Installation & GitOps Bootstrap (Priority: P2)

**Goal**: Install ArgoCD 3.1.9 via Helm chart argo-cd 9.0.1, create App-of-Apps root Application, verify ArgoCD UI accessible at argocd.k8s.orb.local

**Independent Validation**: `kubectl -n argocd get pods` → all Running. ArgoCD UI accessible via port-forward or ingress. Root Application shows `Synced`/`Healthy`.

- [x] T007 [IS2] Create root App-of-Apps Application manifest (plain directory source pointing to argocd/applications/, auto-sync, self-heal) in argocd/applications/root-app-of-apps.yaml
- [x] T008 [IS2] Create idempotent bootstrap script with 6 phases (prereqs, cluster check, ArgoCD helm install, AppProject apply, App-of-Apps apply, post-deploy validation) in scripts/bootstrap.sh
- [x] T009 [IS2] Create ArgoCD health validation script (server, repo-server, app-controller rollout status, Application sync/health check) in validation/post-deploy/check-argocd.sh

**Checkpoint**: ArgoCD running and managing deployments from Git — infrastructure components can be added

---

## Phase 5: Infrastructure Scenario 3 — Starter Infrastructure Components (Priority: P3)

**Goal**: Deploy ingress-nginx, cert-manager (with CA ClusterIssuer), sealed-secrets, and kube-prometheus-stack as ArgoCD Applications with pinned Helm chart versions

**Independent Validation**: Each component's pods are `Running` in their namespace. Ingress routes `*.k8s.orb.local` traffic. ClusterIssuer `local-ca-issuer` is Ready. kubeseal encrypts/decrypts secrets. Grafana accessible at `grafana.k8s.orb.local`.

### ArgoCD Applications (all parallelizable — independent YAML files)

- [x] T010 [P] [IS3] Create ingress-nginx ArgoCD Application (multi-source Helm+Git, chart 4.14.3, sync-wave "1") in argocd/applications/ingress-nginx.yaml
- [x] T011 [P] [IS3] Create cert-manager ArgoCD Application (multi-source Helm+Git, chart 1.19.3, sync-wave "0", ServerSideApply=true) in argocd/applications/cert-manager.yaml
- [x] T012 [P] [IS3] Create sealed-secrets ArgoCD Application (multi-source Helm+Git, chart 2.18.0, sync-wave "1") in argocd/applications/sealed-secrets.yaml
- [x] T013 [P] [IS3] Create kube-prometheus-stack ArgoCD Application (multi-source Helm+Git, chart 81.5.2, sync-wave "2", ServerSideApply=true) in argocd/applications/kube-prometheus-stack.yaml

### Helm Values (all parallelizable — independent value files)

- [x] T014 [P] [IS3] Create ingress-nginx Helm values (controller.service.type: LoadBalancer, watchIngressWithoutClass, resource limits) in argocd/helm-values/ingress-nginx/values.yaml
- [x] T015 [P] [IS3] Create cert-manager Helm values (crds.enabled, crds.keep, resource limits) in argocd/helm-values/cert-manager/values.yaml
- [x] T016 [P] [IS3] Create sealed-secrets Helm values (minimal overrides, resource limits) in argocd/helm-values/sealed-secrets/values.yaml
- [x] T017 [P] [IS3] Create kube-prometheus-stack Helm values (disabled kubeEtcd/kubeControllerManager/kubeScheduler/kubeProxy, 6h retention, Grafana ingress at grafana.k8s.orb.local, ~230m CPU total) in argocd/helm-values/kube-prometheus-stack/values.yaml

### Cluster Configuration

- [x] T018 [P] [IS3] Create system namespace definitions (ingress-nginx, cert-manager, sealed-secrets, monitoring) with kustomization.yaml in kubernetes/cluster-config/namespaces/
- [x] T019 [IS3] Create cert-manager ClusterIssuer chain (selfsigned-issuer, local-ca Certificate with isCA:true, local-ca-issuer CA ClusterIssuer) in kubernetes/cluster-config/cert-manager/cluster-issuer-selfsigned.yaml
- [x] T020 [IS3] Create cluster-config kustomization.yaml referencing namespaces and cert-manager resources in kubernetes/cluster-config/kustomization.yaml

### Validation

- [x] T021 [P] [IS3] Create infrastructure component health check (pod status in ingress-nginx, cert-manager, sealed-secrets, monitoring namespaces; ClusterIssuer readiness) in validation/post-deploy/check-components.sh
- [x] T022 [P] [IS3] Create ingress routing validation (curl argocd.k8s.orb.local, grafana.k8s.orb.local) in validation/post-deploy/check-ingress.sh

**Checkpoint**: All infrastructure components deployed via ArgoCD, ingress routing working, TLS via CA ClusterIssuer, monitoring active

---

## Phase 6: Infrastructure Scenario 4 — Namespace Template & Application Readiness (Priority: P4)

**Goal**: Create a reusable namespace template with ResourceQuota, LimitRange, and NetworkPolicy. Deploy a sample application to validate the full Git → ArgoCD → running pod → ingress-accessible flow.

**Independent Validation**: New namespace has ResourceQuota (2 CPU / 4Gi), LimitRange (100m/128Mi default), and NetworkPolicy. Sample app pod `Running`, reachable via `sample.k8s.orb.local`. Metrics appear in Prometheus.

### Namespace Template

- [x] T023 [P] [IS4] Create namespace template base manifests (kustomization.yaml, namespace.yaml, resource-quota.yaml with 2 CPU/4Gi, limit-range.yaml with 100m/128Mi defaults, deny-all network-policy.yaml with ingress-nginx/monitoring allow rules) in kubernetes/namespace-template/base/
- [x] T024 [IS4] Create namespace template local overlay (kustomization.yaml referencing base, local-specific patches) in kubernetes/namespace-template/overlays/local/
- [x] T025 [IS4] Create namespace-templates ArgoCD Application (Kustomize source, path kubernetes/namespace-template/overlays/local, sync-wave "3") in argocd/applications/namespace-templates.yaml

### Sample Validation Application

- [x] T026 [P] [IS4] Create sample app base manifests (kustomization.yaml, deployment.yaml with nginx:1.27-alpine, service.yaml, ingress.yaml for sample.k8s.orb.local with cert-manager annotation) in kubernetes/apps/sample-app/base/
- [x] T027 [IS4] Create sample app local overlay (kustomization.yaml, patches/replicas.yaml with 1 replica) in kubernetes/apps/sample-app/overlays/local/

**Checkpoint**: Cluster fully ready for application onboarding — end-to-end flow validated from Git commit to accessible service

---

## Phase 7: Polish & Cross-Cutting Concerns

**Purpose**: Documentation, comprehensive validation, and operational readiness

- [x] T028 [P] Create architecture documentation (component diagram, network topology, sync-wave ordering, DNS routing) in docs/architecture.md
- [x] T029 [P] Create operations runbook (common tasks, troubleshooting guide, cluster reset, ArgoCD commands, cert-manager debugging) in docs/runbook.md
- [x] T030 Create manifest validation script (helm template + kubeconform for all Helm values, kustomize build + kubeconform for all overlays, shellcheck for all scripts) in validation/pre-deploy/validate-manifests.sh
- [x] T031 Run all quickstart.md validation scenarios (VS1–VS8: fresh bootstrap, idempotent re-run, self-heal, certificate issuance, ingress routing, namespace template, monitoring, sealed secrets) per specs/001-orbstack-argocd-bootstrap/quickstart.md *(requires live cluster — run after `./scripts/bootstrap.sh`)*

---

## Dependencies & Execution Order

### Phase Dependencies

```
Phase 1: Setup ──────────► Phase 2: Foundational ──────────► Phase 3: IS1 (P1) ──► Phase 4: IS2 (P2) ──► Phase 5: IS3 (P3) ──► Phase 6: IS4 (P4) ──► Phase 7: Polish
```

- **Setup (Phase 1)**: No dependencies — can start immediately
- **Foundational (Phase 2)**: Depends on Setup — creates config files needed by bootstrap
- **IS1 (Phase 3)**: Depends on Foundational — prerequisites script references project structure
- **IS2 (Phase 4)**: Depends on IS1 — bootstrap calls prerequisites first, then installs ArgoCD using foundational configs
- **IS3 (Phase 5)**: Depends on IS2 — ArgoCD must be running to sync child Applications
- **IS4 (Phase 6)**: Depends on IS3 — needs ingress-nginx and cert-manager for sample app routing/TLS
- **Polish (Phase 7)**: Depends on IS3 minimum; IS4 recommended

### Infrastructure Scenario Dependencies

- **IS1 (P1)**: Independent — only needs project structure from Setup
- **IS2 (P2)**: Depends on IS1 — bootstrap script calls prerequisites.sh first
- **IS3 (P3)**: Depends on IS2 — ArgoCD must be running to deploy child Applications
- **IS4 (P4)**: Depends on IS3 — namespace template and sample app need ingress-nginx, cert-manager, monitoring

### Within Each Infrastructure Scenario

- ArgoCD Application YAML and Helm values for same component can be created in parallel [P]
- All child Application YAML + values pairs across components are independent [P]
- Cluster-config manifests (namespaces, ClusterIssuers) can be created in parallel with Applications [P]
- Validation scripts can be created in parallel with provisioning files [P]
- cert-manager ClusterIssuer manifests must be applied AFTER cert-manager CRDs are installed

---

## Parallel Opportunities

### Phase 5: IS3 (Maximum Parallelism — 13 [P] tasks)

```
Batch 1 (all [P] — no dependencies between them):
  T010: ingress-nginx Application YAML
  T011: cert-manager Application YAML
  T012: sealed-secrets Application YAML
  T013: kube-prometheus-stack Application YAML
  T014: ingress-nginx Helm values
  T015: cert-manager Helm values
  T016: sealed-secrets Helm values
  T017: kube-prometheus-stack Helm values
  T018: system namespace definitions
  T021: check-components.sh
  T022: check-ingress.sh

Batch 2 (depends on cert-manager CRD knowledge):
  T019: cert-manager ClusterIssuer chain
  T020: cluster-config kustomization.yaml
```

### Phase 6: IS4 (Partial Parallelism)

```
Batch 1 (all [P]):
  T023: namespace template base
  T026: sample app base

Batch 2 (depends on base):
  T024: namespace template overlay
  T025: namespace-templates ArgoCD Application
  T027: sample app overlay
```

### Phase 7: Polish (Partial Parallelism)

```
Batch 1 (all [P]):
  T028: architecture docs
  T029: runbook docs

Batch 2 (sequential):
  T030: validate-manifests.sh (needs all manifests to exist)
  T031: quickstart validation (needs deployed cluster)
```

---

## Implementation Strategy

### MVP First (IS1 + IS2 Only — Phases 1–4)

1. Complete Phase 1: Setup (T001–T002)
2. Complete Phase 2: Foundational (T003–T004)
3. Complete Phase 3: IS1 — Prerequisites & cluster verification (T005–T006)
4. Complete Phase 4: IS2 — ArgoCD bootstrap (T007–T009)
5. **STOP and VALIDATE**: Run `./scripts/bootstrap.sh` → ArgoCD running, App-of-Apps synced
6. Result: GitOps platform ready, no infrastructure components yet

### Incremental Delivery

1. **MVP**: Setup + Foundational + IS1 + IS2 → ArgoCD managing cluster ✓
2. **+IS3**: Add infrastructure components → ingress, TLS, secrets, monitoring ✓
3. **+IS4**: Add namespace template + sample app → application-ready cluster ✓
4. **+Polish**: Docs + validation suite → production-quality local platform ✓
5. Each increment is independently deployable and validates previous increments

### Suggested Execution Order (Single Developer)

```
Day 1: T001 → T002 → T003 → T004 → T005 → T006 → T007 → T008 → T009
        (Setup + Foundational + IS1 + IS2 — MVP complete, ArgoCD running)

Day 2: T010–T022 in parallel batches
        (IS3 — all infrastructure components deployed via ArgoCD)

Day 3: T023–T027
        (IS4 — namespace template + sample app)
        T028–T031
        (Polish — docs + validation)
```

---

## Notes

- [P] tasks = different files/resources, no creation-time dependencies
- [ISn] label maps each task to its infrastructure scenario for traceability
- All Helm chart versions are pinned (see plan.md Deployment Components table)
- All ArgoCD Applications use `argoproj.io/v1alpha1` API version (unchanged in 3.x)
- Multi-source Application pattern: Helm chart from upstream + values from Git via `$values` ref
- Flannel CNI does NOT enforce NetworkPolicies — policies exist for portability
- DNS: `*.k8s.orb.local` — OrbStack automatic wildcard resolution
- Commit after each task or logical group
- Stop at any checkpoint to validate scenario independently
