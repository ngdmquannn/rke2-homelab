# Lab 6 - File đính kèm

Bộ file mẫu cho Lab 6: Triển khai cụm Kubernetes với RKE2.

## Cấu trúc

```
lab6-files/
├── README.md
├── ansible/
│   ├── inventory.yaml            # Khai báo 3 node (master + 2 worker)
│   ├── group_vars/
│   │   └── all.yml               # Biến chung: version, token, master IP
│   └── playbook.yml              # Playbook cài RKE2 (B.2)
├── manifests/
│   ├── 01-nginx-app.yaml         # Deployment + Service NGINX (B.3)
│   ├── 02-metallb-pool.yaml      # IPAddressPool + L2Advertisement (B.4)
│   ├── 03-rke2-ingress-helmchartconfig.yaml  # Hướng 1: override RKE2 ingress (B.5)
│   └── 04-ingress.yaml           # Ingress object cho nhomX.local (B.5)
└── helm-values/
    ├── metallb-values.yaml       # Option B của B.4: cài MetalLB qua Helm
    └── ingress-nginx-values.yaml # Cách 17.B của B.5: cài ingress-nginx qua Helm
```

## Trước khi chạy

1. **Thay biến `X`** trong tất cả file thành 2 số cuối MSSV của bạn:
   - `ansible/inventory.ini` — IP của 3 node
   - `ansible/group_vars/all.yml` — `master_ip`
   - `manifests/02-metallb-pool.yaml` — dải IP pool
2. **Thay `nhomX.local`** trong `manifests/04-ingress.yaml` thành domain của nhóm.
3. **SSH key** đã được copy lên cả 3 node bằng `ssh-copy-id`.

## Thứ tự chạy

### B.2 - Cài cluster
```bash
cd ansible/
ansible-playbook -i inventory.ini playbook.yml
export KUBECONFIG=$PWD/kubeconfig
kubectl get nodes -o wide
```

### B.3 - Deploy app
```bash
kubectl apply -f manifests/01-nginx-app.yaml
kubectl scale deployment/web --replicas=4
kubectl get pods -o wide
```

### B.4 - MetalLB

**Option A — Manifest:**
```bash
kubectl apply -f https://raw.githubusercontent.com/metallb/metallb/v0.14.8/config/manifests/metallb-native.yaml
kubectl wait -n metallb-system --for=condition=ready pod --all --timeout=180s
```

**Option B — Helm:**
```bash
helm repo add metallb https://metallb.github.io/metallb
helm repo update
helm install metallb metallb/metallb \
  --namespace metallb-system --create-namespace \
  --version 0.14.8 \
  -f helm-values/metallb-values.yaml --wait
```

Sau đó (chung cho cả 2 option):
```bash
kubectl apply -f manifests/02-metallb-pool.yaml
kubectl patch svc web-svc -p '{"spec":{"type":"LoadBalancer"}}'
kubectl get svc web-svc
```

### B.5 - Ingress

**Hướng 1 — Dùng rke2-ingress-nginx có sẵn:**
```bash
# Copy file vào master:
scp manifests/03-rke2-ingress-helmchartconfig.yaml \
    ubuntu@192.168.X.10:/tmp/

# Trên master:
sudo mv /tmp/03-rke2-ingress-helmchartconfig.yaml \
        /var/lib/rancher/rke2/server/manifests/rke2-ingress-nginx-config.yaml

# Đợi ~30-60s rồi kiểm tra:
kubectl get svc -n kube-system rke2-ingress-nginx-controller
```

**Hướng 2 — Cài ingress-nginx riêng:**
```bash
# Disable bản mặc định: uncomment block `disable:` trong
# ansible/group_vars/all.yml hoặc trực tiếp /etc/rancher/rke2/config.yaml
# trên master, rồi restart rke2-server.

# Cách 17.A - Manifest:
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.11.2/deploy/static/provider/cloud/deploy.yaml

# Cách 17.B - Helm:
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo update
helm install ingress-nginx ingress-nginx/ingress-nginx \
  --namespace ingress-nginx --create-namespace \
  -f helm-values/ingress-nginx-values.yaml --wait
```

Sau đó (chung):
```bash
kubectl patch svc web-svc -p '{"spec":{"type":"ClusterIP"}}'
kubectl apply -f manifests/04-ingress.yaml
kubectl get ingress
```

Lấy EXTERNAL-IP của Ingress Controller, thêm vào `/etc/hosts` của máy client:
```
<INGRESS_EXTERNAL_IP>  nhomX.local
```

Mở browser truy cập `http://nhomX.local/` → trang "Welcome to nginx!".
