# Operations Runbook

## Common Tasks

### Bootstrap the Cluster

```bash
# Fresh install (runs prerequisites + ArgoCD + App-of-Apps)
./scripts/bootstrap.sh

# Skip prerequisites check (faster re-runs)
./scripts/bootstrap.sh --skip-prereq

# Dry run (show what would be done)
./scripts/bootstrap.sh --dry-run

# Verbose output
./scripts/bootstrap.sh --verbose
```

### Access ArgoCD UI

```bash
# Get admin password
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d && echo

# Via ingress (after ingress-nginx is deployed)
open https://argocd.k8s.orb.local

# Via port-forward (before ingress-nginx is ready)
kubectl -n argocd port-forward svc/argocd-server 8080:443
open https://localhost:8080
```

### Access Grafana

```bash
# Default credentials: admin / admin
open https://grafana.k8s.orb.local

# Via port-forward
kubectl -n monitoring port-forward svc/prometheus-grafana 3000:80
open http://localhost:3000
```

### ArgoCD CLI

```bash
# Login (via port-forward)
ARGOCD_PASS=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)
argocd login localhost:8080 --username admin --password "$ARGOCD_PASS" --insecure

# List all applications
argocd app list

# Sync a specific app
argocd app sync ingress-nginx

# Force sync all apps
argocd app sync --all

# Get app details
argocd app get cert-manager
```

### Sealed Secrets

```bash
# Encrypt a secret
kubectl create secret generic my-secret \
  --from-literal=password=mysecretvalue \
  --dry-run=client -o yaml | \
  kubeseal --controller-namespace sealed-secrets --format yaml > my-sealed-secret.yaml

# Verify controller is running
kubectl -n sealed-secrets get pods

# Fetch the public key
kubeseal --controller-namespace sealed-secrets --fetch-cert > sealed-secrets-cert.pem
```

---

## Troubleshooting

### ArgoCD Application Stuck in "Progressing"

```bash
# Check Application status
kubectl -n argocd get app <app-name> -o yaml | grep -A 20 'status:'

# Check events
kubectl -n argocd get events --sort-by='.lastTimestamp' | grep <app-name>

# Force hard refresh
argocd app get <app-name> --hard-refresh

# Delete and let App-of-Apps recreate
kubectl -n argocd delete app <app-name>
# ArgoCD will re-create it from the App-of-Apps directory
```

### cert-manager ClusterIssuer Not Ready

```bash
# Check ClusterIssuer status
kubectl get clusterissuer -o wide

# Check cert-manager logs
kubectl -n cert-manager logs -l app.kubernetes.io/name=cert-manager --tail=50

# Check CA certificate
kubectl -n cert-manager get certificate local-ca -o yaml

# Check the CA secret
kubectl -n cert-manager get secret local-ca-key-pair

# Restart cert-manager
kubectl -n cert-manager rollout restart deployment cert-manager
```

### Ingress Not Routing Traffic

```bash
# Check ingress controller pods
kubectl -n ingress-nginx get pods

# Check ingress resources
kubectl get ingress -A

# Check LoadBalancer service
kubectl -n ingress-nginx get svc

# Verify DNS resolution
nslookup argocd.k8s.orb.local
nslookup grafana.k8s.orb.local

# Test directly
curl -vk https://argocd.k8s.orb.local

# Check ingress controller logs
kubectl -n ingress-nginx logs -l app.kubernetes.io/component=controller --tail=50
```

### Pods Not Starting (ResourceQuota)

```bash
# Check ResourceQuota usage
kubectl -n <namespace> describe resourcequota

# Check LimitRange
kubectl -n <namespace> describe limitrange

# Check pod events
kubectl -n <namespace> describe pod <pod-name>

# If quota is exhausted, either reduce other workloads or increase quota
```

### kube-prometheus-stack CRD Issues

```bash
# ServerSideApply should handle CRDs, but if issues persist:
kubectl get crd | grep monitoring.coreos.com

# If CRDs are missing, sync with ServerSideApply
argocd app sync kube-prometheus-stack --server-side

# Check for CRD conflicts
kubectl get crd prometheuses.monitoring.coreos.com -o yaml | grep -A 5 'managedFields'
```

### OrbStack Kubernetes Not Responding

```bash
# Check OrbStack status
orb status

# Restart Kubernetes
orb restart k8s

# Full OrbStack restart (last resort)
orb restart

# Verify node is back
kubectl --context orbstack get nodes
```

---

## Cluster Reset

### Soft Reset (Keep OrbStack, Reinstall Everything)

```bash
# Delete all ArgoCD applications
kubectl -n argocd delete app --all

# Delete ArgoCD
helm uninstall argocd -n argocd
kubectl delete namespace argocd

# Delete infrastructure namespaces
kubectl delete namespace ingress-nginx cert-manager sealed-secrets monitoring sample-app

# Re-run bootstrap
./scripts/bootstrap.sh
```

### Hard Reset (Full Cluster Rebuild)

```bash
# Reset OrbStack Kubernetes
orb delete k8s
orb start k8s

# Wait for cluster ready
kubectl --context orbstack get nodes

# Re-run bootstrap
./scripts/bootstrap.sh
```

---

## Validation Commands

```bash
# Pre-deploy: Cluster health
./validation/pre-deploy/check-cluster.sh

# Post-deploy: ArgoCD health
./validation/post-deploy/check-argocd.sh

# Post-deploy: All infrastructure components
./validation/post-deploy/check-components.sh

# Post-deploy: Ingress routing
./validation/post-deploy/check-ingress.sh

# Pre-deploy: Manifest validation (offline, no cluster needed)
./validation/pre-deploy/validate-manifests.sh
```
