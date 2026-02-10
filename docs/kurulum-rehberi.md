# Kurulum Rehberi: OrbStack, Kubernetes & ArgoCD

Bu rehber, macOS ARM (Apple Silicon) üzerinde sıfırdan yerel bir Kubernetes geliştirme platformu kurmak için adım adım tüm süreci açıklar.

---

## İçindekiler

1. [Gereksinimler](#1-gereksinimler)
2. [OrbStack Kurulumu](#2-orbstack-kurulumu)
3. [Kubernetes Doğrulama](#3-kubernetes-doğrulama)
4. [CLI Araçlarının Kurulumu](#4-cli-araçlarının-kurulumu)
5. [Projenin Klonlanması](#5-projenin-klonlanması)
6. [ArgoCD Bootstrap](#6-argocd-bootstrap)
7. [Kurulum Doğrulama](#7-kurulum-doğrulama)
8. [Servislere Erişim](#8-servislere-erişim)
9. [Sık Karşılaşılan Sorunlar ve Çözümleri](#9-sık-karşılaşılan-sorunlar-ve-çözümleri)

---

## 1. Gereksinimler

| Gereksinim | Minimum | Açıklama |
|-----------|---------|----------|
| macOS | 13.0+ (Ventura) | Apple Silicon (M1/M2/M3/M4) |
| RAM | 8 GiB | 16 GiB önerilir |
| CPU | 4 çekirdek | Apple Silicon varsayılan |
| Disk | 10 GB boş alan | Container image'ları için |
| İnternet | Gerekli | Helm chart ve image indirmek için |
| Homebrew | Son sürüm | Paket yöneticisi |

### Homebrew Kurulumu (yoksa)

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

Kurulumdan sonra terminal'i yeniden açın veya:

```bash
eval "$(/opt/homebrew/bin/brew shellenv)"
```

---

## 2. OrbStack Kurulumu

OrbStack, macOS üzerinde hafif bir Docker ve Kubernetes runtime'ıdır. Docker Desktop'a göre çok daha az kaynak tüketir.

### 2.1 Homebrew ile Kurulum

```bash
brew install --cask orbstack
```

### 2.2 İlk Çalıştırma

1. **Spotlight** veya **Launchpad**'den OrbStack'i açın
2. Lisans sözleşmesini kabul edin
3. OrbStack otomatik olarak başlayacaktır (menü çubuğunda OrbStack simgesi görünür)

### 2.3 Kubernetes'i Etkinleştirme

OrbStack'te Kubernetes varsayılan olarak aktiftir. Eğer aktif değilse:

**Yöntem 1 — GUI:**
1. Menü çubuğundaki OrbStack simgesine tıklayın
2. **Settings → Kubernetes** bölümüne gidin
3. **Enable Kubernetes** seçeneğini açın

**Yöntem 2 — Terminal:**

```bash
orb start k8s
```

### 2.4 Kubernetes'in Başladığını Doğrulama

```bash
# kubectl zaten OrbStack ile birlikte gelir
kubectl --context orbstack get nodes
```

Beklenen çıktı:

```
NAME       STATUS   ROLES                  AGE   VERSION
orbstack   Ready    control-plane,master   1m    v1.31.x
```

> **Not**: Node durumunun `Ready` olması 30-60 saniye sürebilir. `NotReady` görürseniz biraz bekleyin.

---

## 3. Kubernetes Doğrulama

Cluster'ın sağlıklı olduğunu doğrulamak için:

```bash
# Aktif context'in orbstack olduğunu kontrol edin
kubectl config current-context
# → orbstack

# API server sağlık kontrolü
kubectl get --raw /healthz
# → ok

# Sistem podlarını kontrol edin
kubectl get pods -n kube-system
```

Tüm system podları (`coredns`, `kube-proxy`, vb.) `Running` durumunda olmalıdır.

### DNS Testi

OrbStack, `*.k8s.orb.local` alanı için otomatik DNS çözümlemesi sağlar:

```bash
nslookup test.k8s.orb.local
```

Bu komut bir IP adresi döndürmelidir. Bu sayede ingress tanımlarında `*.k8s.orb.local` alt alan adlarını kullanabilirsiniz.

---

## 4. CLI Araçlarının Kurulumu

OrbStack `kubectl` ve `kustomize` ile birlikte gelir. Ek olarak şu araçlara ihtiyacınız olacak:

```bash
# Helm — Kubernetes paket yöneticisi
brew install helm

# kubeseal — Sealed Secrets şifreleme aracı
brew install kubeseal

# kubeconform — Manifest doğrulama aracı (opsiyonel)
brew install kubeconform

# shellcheck — Shell script linter (opsiyonel)
brew install shellcheck
```

### Kurulumu Doğrulama

```bash
kubectl version --client --short 2>/dev/null || kubectl version --client
helm version --short
kustomize version
kubeseal --version
```

Tüm komutlar sürüm bilgisi döndürmelidir.

---

## 5. Projenin Klonlanması

```bash
git clone https://github.com/hbasria/specops-orbstack-argocd.git
cd specops-orbstack-argocd
```

### Proje Yapısı

```
├── scripts/
│   ├── bootstrap.sh              # Ana kurulum scripti
│   └── prerequisites.sh          # Araç kontrolü & kurulumu
├── argocd/
│   ├── applications/             # ArgoCD Application tanımları
│   ├── helm-values/              # Her bileşen için Helm değerleri
│   └── projects/                 # ArgoCD AppProject tanımı
├── kubernetes/
│   ├── cluster-config/           # Namespace ve ClusterIssuer tanımları
│   ├── namespace-template/       # Yeni proje namespace şablonu
│   └── apps/sample-app/          # Örnek uygulama
├── validation/
│   ├── pre-deploy/               # Kurulum öncesi doğrulama
│   └── post-deploy/              # Kurulum sonrası doğrulama
└── docs/                         # Dokümantasyon
```

---

## 6. ArgoCD Bootstrap

Bootstrap scripti 6 aşamada çalışır ve **idempotent**tir — güvenle tekrar çalıştırılabilir.

### 6.1 Bootstrap'ı Çalıştırma

```bash
./scripts/bootstrap.sh
```

### 6.2 Bootstrap Aşamaları

Script sırasıyla şu işlemleri yapar:

| Aşama | İşlem | Açıklama |
|-------|-------|----------|
| 1/6 | Prerequisites | OrbStack, kubectl, helm, kustomize, kubeseal kontrolü |
| 2/6 | Cluster Check | Node Ready, API Server /healthz, CoreDNS kontrolleri |
| 3/6 | ArgoCD Install | ArgoCD 3.1.9'u Helm ile `argocd` namespace'ine kurar |
| 4/6 | AppProject | `infrastructure` AppProject'i oluşturur |
| 5/6 | App-of-Apps | Root Application'ı uygular, sync bekler |
| 6/6 | Validation | ArgoCD, bileşen ve ingress doğrulamaları |

### 6.3 Bootstrap Seçenekleri

```bash
# Standart kurulum
./scripts/bootstrap.sh

# Prerequisites kontrolünü atla (hızlı tekrar çalıştırma)
./scripts/bootstrap.sh --skip-prereq

# Kuru çalıştırma (hiçbir şey uygulanmaz, sadece doğrulama)
./scripts/bootstrap.sh --dry-run

# Detaylı çıktı (debug için)
./scripts/bootstrap.sh --verbose
```

### 6.4 Bootstrap Sonrası

Script başarıyla tamamlandığında şunu göreceksiniz:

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

### 6.5 ArgoCD'nin Dağıttığı Bileşenler

Bootstrap sonrasında ArgoCD aşağıdaki bileşenleri otomatik olarak sync-wave sırasına göre dağıtır:

| Sync Wave | Bileşen | Namespace | Helm Chart | Amaç |
|-----------|---------|-----------|------------|------|
| 0 | cert-manager | cert-manager | v1.19.3 | TLS sertifika yönetimi |
| 1 | ingress-nginx | ingress-nginx | v4.14.3 | HTTP/HTTPS yönlendirme |
| 1 | sealed-secrets | sealed-secrets | v2.18.0 | Git-güvenli secret şifreleme |
| 2 | kube-prometheus-stack | monitoring | v81.5.2 | Prometheus + Grafana izleme |
| 3 | namespace-templates | sample-app | Kustomize | Namespace şablonu |

> Bileşenler tamamen sync olana kadar 3-5 dakika sürebilir. `kubectl -n argocd get applications` ile durumu izleyebilirsiniz.

---

## 7. Kurulum Doğrulama

### 7.1 ArgoCD Application Durumu

```bash
kubectl -n argocd get applications
```

Beklenen çıktı — tüm uygulamalar `Synced` ve `Healthy`:

```
NAME                    SYNC STATUS   HEALTH STATUS
root-app-of-apps        Synced        Healthy
ingress-nginx           Synced        Healthy
cert-manager            Synced        Healthy
sealed-secrets          Synced        Healthy
kube-prometheus-stack   Synced        Healthy
namespace-templates     Synced        Healthy
```

### 7.2 Doğrulama Scriptleri

Proje, her aşama için hazır doğrulama scriptleri içerir:

```bash
# Cluster sağlık kontrolü
./validation/pre-deploy/check-cluster.sh

# ArgoCD sağlık kontrolü
./validation/post-deploy/check-argocd.sh

# Tüm altyapı bileşenleri kontrolü
./validation/post-deploy/check-components.sh

# Ingress yönlendirme kontrolü
./validation/post-deploy/check-ingress.sh

# Manifest doğrulama (offline, cluster gerekmez)
./validation/pre-deploy/validate-manifests.sh
```

### 7.3 Pod Durumu Kontrolü

```bash
# Tüm namespace'lerdeki podları kontrol edin
for ns in argocd ingress-nginx cert-manager sealed-secrets monitoring; do
  echo "=== $ns ==="
  kubectl get pods -n "$ns"
  echo ""
done
```

Tüm podlar `Running` veya `Completed` durumunda olmalıdır.

---

## 8. Servislere Erişim

### 8.1 ArgoCD UI

```bash
# Tarayıcıda aç
open https://argocd.k8s.orb.local
```

| Alan | Değer |
|------|-------|
| URL | `https://argocd.k8s.orb.local` |
| Kullanıcı | `admin` |
| Şifre | Aşağıdaki komutla alınır |

```bash
# Admin şifresini öğrenme
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d && echo
```

> **Not**: Self-signed sertifika kullandığımız için tarayıcı güvenlik uyarısı gösterecektir. "Advanced → Proceed" ile devam edebilirsiniz.

**Eğer ingress henüz hazır değilse** (ingress-nginx sync olmadıysa), port-forward kullanın:

```bash
kubectl -n argocd port-forward svc/argocd-server 8080:443
open https://localhost:8080
```

### 8.2 Grafana

```bash
open https://grafana.k8s.orb.local
```

| Alan | Değer |
|------|-------|
| URL | `https://grafana.k8s.orb.local` |
| Kullanıcı | `admin` |
| Şifre | `admin` |

İlk girişte şifre değiştirmeniz istenecektir — yerel geliştirme için "Skip" diyebilirsiniz.

**Port-forward alternatifi:**

```bash
kubectl -n monitoring port-forward svc/prometheus-grafana 3000:80
open http://localhost:3000
```

### 8.3 Örnek Uygulama

Bootstrap sonrası namespace-templates sync olduktan sonra:

```bash
open https://sample.k8s.orb.local
```

nginx karşılama sayfasını görmelisiniz.

---

## 9. Sık Karşılaşılan Sorunlar ve Çözümleri

### 9.1 OrbStack / Kubernetes Sorunları

#### `kubectl: connection refused` veya `Unable to connect to the server`

**Sebep**: OrbStack Kubernetes çalışmıyor.

```bash
# OrbStack durumunu kontrol edin
orb status

# Kubernetes'i başlatın
orb start k8s

# OrbStack tamamen durmuşsa
orb start
```

#### Node durumu `NotReady`

**Sebep**: Kubernetes henüz başlatılıyor. Genellikle 30-60 saniye sürer.

```bash
# Bekleyin ve tekrar kontrol edin
kubectl --context orbstack wait --for=condition=Ready node --all --timeout=120s
```

Eğer 2 dakikadan uzun süre `NotReady` kalıyorsa:

```bash
# Kubernetes'i yeniden başlatın
orb restart k8s
```

#### kubectl farklı bir context kullanıyor (Docker Desktop, minikube vb.)

**Sebep**: Aktif context `orbstack` değil.

```bash
# Mevcut context'i kontrol edin
kubectl config current-context

# orbstack context'ine geçin
kubectl config use-context orbstack

# Doğrulayın
kubectl get nodes
```

#### OrbStack güncellemesi sonrası Kubernetes çalışmıyor

```bash
# Kubernetes'i resetleyin
orb delete k8s
orb start k8s

# Bootstrap'ı tekrar çalıştırın
./scripts/bootstrap.sh
```

---

### 9.2 ArgoCD Sorunları

#### Helm install sırasında `Error: INSTALLATION FAILED: cannot re-use a name that is still in use`

**Sebep**: Önceki bir kurulumun kalıntısı.

```bash
# Mevcut kurulumu kaldırıp tekrar kurun
helm uninstall argocd -n argocd
./scripts/bootstrap.sh
```

#### ArgoCD Application `OutOfSync` durumunda kalıyor

**Sebep 1**: Git repo URL'si yanlış veya erişilemez.

```bash
# Application'daki repo URL'sini kontrol edin
kubectl -n argocd get app <uygulama-adı> -o jsonpath='{.spec.source.repoURL}'

# Eğer repo URL'si yanlışsa, Application YAML'ını düzeltip tekrar apply edin
```

**Sebep 2**: ArgoCD henüz sync döngüsünü tamamlamamış.

```bash
# Manuel sync tetikleyin
kubectl -n argocd patch app <uygulama-adı> --type merge -p '{"operation":{"sync":{}}}'

# veya tüm uygulamaları sync edin (ArgoCD CLI gerekir)
# brew install argocd
# argocd app sync --all
```

#### ArgoCD Application `Progressing` durumunda takılıyor

**Sebep**: Bir deployment rollout'u tamamlanamıyor (genellikle kaynak yetersizliği veya image pull hatası).

```bash
# Detaylı durum bilgisini inceleyin
kubectl -n argocd get app <uygulama-adı> -o yaml | grep -A 30 'status:'

# İlgili namespace'teki podlara bakın
kubectl get pods -n <hedef-namespace>
kubectl describe pod <pod-adı> -n <hedef-namespace>

# Zorla hard refresh
kubectl -n argocd patch app <uygulama-adı> --type merge \
  -p '{"metadata":{"annotations":{"argocd.argoproj.io/refresh":"hard"}}}'
```

#### ArgoCD admin şifresi bulunamıyor

**Sebep**: Secret silinmiş veya ArgoCD henüz oluşturmamış.

```bash
# Secret'ın var olup olmadığını kontrol edin
kubectl -n argocd get secret argocd-initial-admin-secret

# Yoksa ArgoCD podlarının çalıştığını doğrulayın
kubectl -n argocd get pods

# Pod'lar çalışıyorsa ama secret yoksa, şifreyi sıfırlayın
kubectl -n argocd patch secret argocd-secret -p \
  '{"stringData":{"admin.password":"","admin.passwordMtime":""}}'
kubectl -n argocd rollout restart deployment argocd-server
```

---

### 9.3 Ingress / DNS Sorunları

#### `*.k8s.orb.local` adresleri çözümlenemiyor

**Sebep**: OrbStack DNS servisi çalışmıyor.

```bash
# DNS çözümlemesini test edin
nslookup argocd.k8s.orb.local

# OrbStack'i yeniden başlatın
orb restart

# macOS DNS cache'ini temizleyin
sudo dscacheutil -flushcache
sudo killall -HUP mDNSResponder
```

#### Ingress 404 döndürüyor

**Sebep 1**: ingress-nginx controller henüz hazır değil.

```bash
# Controller pod durumunu kontrol edin
kubectl -n ingress-nginx get pods

# LoadBalancer servisini kontrol edin
kubectl -n ingress-nginx get svc
```

**Sebep 2**: Ingress kaynağında `ingressClassName` eksik.

```bash
# Tüm ingress kaynaklarını listeleyin
kubectl get ingress -A

# Belirli bir ingress'in detayını görün
kubectl describe ingress <ingress-adı> -n <namespace>
```

**Sebep 3**: IngressClass tanımlı değil.

```bash
# IngressClass kontrolü
kubectl get ingressclass
# "nginx" ingressclass görünmeli
```

#### HTTPS sertifikası geçersiz veya oluşturulmuyor

**Sebep**: cert-manager veya ClusterIssuer hazır değil.

```bash
# cert-manager podlarını kontrol edin
kubectl -n cert-manager get pods

# ClusterIssuer durumunu kontrol edin
kubectl get clusterissuer
# selfsigned-issuer ve local-ca-issuer "True" olmalı

# Certificate durumunu kontrol edin
kubectl -n cert-manager get certificate local-ca
# Ready: True olmalı

# Eğer ClusterIssuer Ready değilse, cert-manager loglarına bakın
kubectl -n cert-manager logs -l app.kubernetes.io/name=cert-manager --tail=30
```

---

### 9.4 Monitoring Sorunları

#### kube-prometheus-stack podları başlamıyor

**Sebep 1**: CRD çakışması (önceki kurulumdan kalma).

```bash
# CRD'leri kontrol edin
kubectl get crd | grep monitoring.coreos.com

# ServerSideApply ile sync edin
kubectl -n argocd patch app kube-prometheus-stack --type merge \
  -p '{"spec":{"syncPolicy":{"syncOptions":["ServerSideApply=true"]}}}'
```

**Sebep 2**: Yetersiz kaynak.

```bash
# Node kaynak kullanımını kontrol edin
kubectl top nodes
kubectl top pods -n monitoring --sort-by=memory

# Eğer makinede yeterli kaynak yoksa, values.yaml'daki resource limitlerini düşürün
```

#### Grafana'da `Pending` durumunda takılıyor

**Sebep**: PVC (Persistent Volume Claim) sorunu. Yerel geliştirmede persistence devre dışı olmalıdır.

```bash
# Grafana pod durumunu kontrol edin
kubectl describe pod -n monitoring -l app.kubernetes.io/name=grafana

# PVC varsa silin
kubectl -n monitoring delete pvc -l app.kubernetes.io/name=grafana
```

`argocd/helm-values/kube-prometheus-stack/values.yaml` dosyasında `persistence.enabled: false` olduğundan emin olun.

#### Prometheus scrape target'ları boş

```bash
# Prometheus'a port-forward ile erişin
kubectl -n monitoring port-forward svc/prometheus-prometheus 9090:9090 &

# Target sayısını kontrol edin
curl -s http://localhost:9090/api/v1/targets | python3 -m json.tool | grep -c '"health"'

# Port-forward'ı kapatın
kill %1
```

---

### 9.5 Sealed Secrets Sorunları

#### `kubeseal: error: cannot fetch certificate`

**Sebep**: Sealed Secrets controller çalışmıyor veya yanlış namespace/isim kullanılıyor.

```bash
# Controller pod durumunu kontrol edin
kubectl -n sealed-secrets get pods

# Doğru controller adı ve namespace ile deneyin
kubeseal --controller-name sealed-secrets \
  --controller-namespace sealed-secrets \
  --fetch-cert
```

#### Sealed Secret uygulandı ama Secret oluşmuyor

**Sebep**: SealedSecret farklı bir cluster için şifrelenmiş (her cluster'ın kendine ait anahtarı vardır).

```bash
# Controller loglarını kontrol edin
kubectl -n sealed-secrets logs -l app.kubernetes.io/name=sealed-secrets --tail=20

# Cluster resetlenmiş ise, tüm SealedSecret'ları yeni anahtarla tekrar şifreleyin
kubeseal --controller-namespace sealed-secrets --fetch-cert > /tmp/cert.pem
# Sonra her secret'ı --cert /tmp/cert.pem ile yeniden şifreleyin
```

---

### 9.6 Genel Sorunlar

#### Bootstrap 10 dakikadan uzun sürüyor

**Olası sebepler:**
- Yavaş internet bağlantısı (image pull süresi)
- Yetersiz sistem kaynağı
- Çok sayıda arka plan uygulaması çalışıyor

```bash
# Hangi pod'ların image çektiğini kontrol edin
kubectl get events --all-namespaces --sort-by='.lastTimestamp' | grep -i pull

# Kaynak kullanımını kontrol edin
kubectl top nodes
```

#### Tekrar kurulum yapmak istiyorum (temiz başlangıç)

```bash
# Yöntem 1: Sadece ArgoCD'yi kaldır
helm uninstall argocd -n argocd
kubectl delete namespace argocd ingress-nginx cert-manager sealed-secrets monitoring sample-app
./scripts/bootstrap.sh

# Yöntem 2: Tüm cluster'ı sıfırla (en temiz yol)
orb delete k8s
orb start k8s
kubectl --context orbstack wait --for=condition=Ready node --all --timeout=120s
./scripts/bootstrap.sh
```

#### `helm upgrade` sırasında "another operation is in progress" hatası

**Sebep**: Önceki bir Helm işlemi yarıda kalmış.

```bash
# Bekleyen release'i kontrol edin
helm list -n argocd --all

# Yarıda kalan release'i geri alın
helm rollback argocd -n argocd

# Veya bozulan secret'ları temizleyin
kubectl -n argocd delete secret -l owner=helm,status=pending-install
kubectl -n argocd delete secret -l owner=helm,status=pending-upgrade
```

---

## Hızlı Referans

```bash
# ArgoCD admin şifresi
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d && echo

# Tüm ArgoCD uygulamalarını göster
kubectl -n argocd get applications

# Tüm pod'ları namespace'e göre göster
kubectl get pods -A | grep -v kube-system

# Cluster'ı tamamen sıfırla
orb delete k8s && orb start k8s && ./scripts/bootstrap.sh
```
