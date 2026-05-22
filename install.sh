#!/usr/bin/env bash
# ===========================================================
# Lab 6 - RKE2 cluster bootstrap (1 master + 2 workers)
#
# Cách dùng:
#   curl -sfL https://raw.githubusercontent.com/ngdmquannn/rke2-homelab/main/install.sh | bash
#   hoặc tải về:  bash install.sh
#
# Script sẽ:
#   1. Cài Ansible nếu chưa có
#   2. Cài collection cần thiết (community.general, ansible.posix)
#   3. Wizard hỏi IP + SSH user của 3 node
#   4. Sinh inventories.yaml + group_vars/all.yml
#   5. Chạy playbook cài RKE2
# ===========================================================
set -euo pipefail

# ---- Cấu hình ----
REPO_RAW="https://raw.githubusercontent.com/ngdmquannn/rke2-homelab/main"
WORKDIR="${LAB6_DIR:-$HOME/rke2-homelab}"
RKE2_VERSION="v1.30.5+rke2r1"

C_GREEN='\033[0;32m'; C_YELLOW='\033[1;33m'; C_RED='\033[0;31m'; C_BLUE='\033[0;34m'; C_OFF='\033[0m'
info()  { echo -e "${C_BLUE}[i]${C_OFF} $*"; }
ok()    { echo -e "${C_GREEN}[✓]${C_OFF} $*"; }
warn()  { echo -e "${C_YELLOW}[!]${C_OFF} $*"; }
err()   { echo -e "${C_RED}[✗]${C_OFF} $*" >&2; }
die()   { err "$*"; exit 1; }

# ---- 1. Kiểm tra & cài Ansible ----
install_ansible() {
  if command -v ansible-playbook >/dev/null 2>&1; then
    ok "Ansible đã có: $(ansible --version | head -1)"
    return
  fi
  warn "Chưa có Ansible — đang cài..."
  if   command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update -y && sudo apt-get install -y ansible
  elif command -v dnf >/dev/null 2>&1; then
    sudo dnf install -y ansible
  elif command -v yum >/dev/null 2>&1; then
    sudo yum install -y ansible
  elif command -v brew >/dev/null 2>&1; then
    brew install ansible
  elif command -v pip3 >/dev/null 2>&1; then
    pip3 install --user ansible
  else
    die "Không tìm thấy package manager nào (apt/dnf/yum/brew/pip3). Cài Ansible thủ công rồi chạy lại."
  fi
  command -v ansible-playbook >/dev/null 2>&1 || die "Cài Ansible thất bại."
  ok "Đã cài Ansible: $(ansible --version | head -1)"
}

# ---- 2. Cài collection ----
install_collections() {
  info "Cài Ansible collections cần thiết..."
  ansible-galaxy collection install community.general ansible.posix >/dev/null
  ok "Collections sẵn sàng (community.general, ansible.posix)"
}

# ---- 3. Tải file playbook (nếu chạy qua curl|bash) ----
fetch_files() {
  mkdir -p "$WORKDIR/ansible/group_vars"
  cd "$WORKDIR"
  if [[ -f "ansible/playbook.yml" ]]; then
    ok "Đã có sẵn playbook trong $WORKDIR"
    return
  fi
  info "Tải playbook từ repo..."
  curl -sfL "$REPO_RAW/ansible/playbook.yml" -o ansible/playbook.yml \
    || die "Không tải được playbook.yml — kiểm tra REPO_RAW trong script."
  curl -sfL "$REPO_RAW/ansible/ansible.cfg"  -o ansible/ansible.cfg || true
  ok "Đã tải playbook về $WORKDIR/ansible/"
}

# ---- Hàm validate IP ----
valid_ip() {
  local ip=$1
  [[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  local IFS='.'; read -ra o <<< "$ip"
  for n in "${o[@]}"; do (( n <= 255 )) || return 1; done
  return 0
}

ask_ip() {
  local prompt=$1 ip
  while true; do
    read -rp "$(echo -e "${C_YELLOW}?${C_OFF} $prompt: ")" ip
    if valid_ip "$ip"; then echo "$ip"; return; fi
    err "IP không hợp lệ, nhập lại."
  done
}

# ---- 4. Wizard ----
wizard() {
  echo
  echo -e "${C_BLUE}==== Lab 6 RKE2 — Cấu hình cluster ====${C_OFF}"
  echo "Nhập thông tin 3 node (master dùng IP, không dùng hostname)."
  echo

  MASTER_IP=$(ask_ip "IP node MASTER")
  WORKER1_IP=$(ask_ip "IP node WORKER 1")
  WORKER2_IP=$(ask_ip "IP node WORKER 2")

  read -rp "$(echo -e "${C_YELLOW}?${C_OFF} SSH user [ubuntu]: ")" SSH_USER
  SSH_USER=${SSH_USER:-ubuntu}
  read -rp "$(echo -e "${C_YELLOW}?${C_OFF} SSH port [22]: ")" SSH_PORT
  SSH_PORT=${SSH_PORT:-22}
  read -rp "$(echo -e "${C_YELLOW}?${C_OFF} RKE2 token [lab6-uit-secret-token]: ")" RKE2_TOKEN
  RKE2_TOKEN=${RKE2_TOKEN:-lab6-uit-secret-token}

  echo
  echo -e "${C_BLUE}-- Xác nhận --${C_OFF}"
  echo "  master  : $MASTER_IP"
  echo "  worker1 : $WORKER1_IP"
  echo "  worker2 : $WORKER2_IP"
  echo "  ssh     : $SSH_USER@<node>:$SSH_PORT"
  echo "  token   : $RKE2_TOKEN"
  echo
  read -rp "$(echo -e "${C_YELLOW}?${C_OFF} Đúng chưa? [y/N]: ")" confirm
  [[ ${confirm,,} == y ]] || die "Đã hủy."
}

# ---- 5. Sinh file cấu hình ----
generate_config() {
  info "Sinh inventories.yaml + group_vars/all.yml..."

  cat > "$WORKDIR/ansible/inventories.yaml" <<EOF
all:
  children:
    master:
      hosts:
        rke2-master:
          ansible_host: $MASTER_IP
          ansible_user: $SSH_USER
          ansible_port: $SSH_PORT
    worker:
      hosts:
        rke2-worker1:
          ansible_host: $WORKER1_IP
          ansible_user: $SSH_USER
          ansible_port: $SSH_PORT
        rke2-worker2:
          ansible_host: $WORKER2_IP
          ansible_user: $SSH_USER
          ansible_port: $SSH_PORT
EOF

  cat > "$WORKDIR/ansible/group_vars/all.yml" <<EOF
---
# Sinh tự động bởi install.sh
rke2_version: "$RKE2_VERSION"
rke2_token: "$RKE2_TOKEN"
master_ip: "$MASTER_IP"
EOF

  ok "Đã sinh cấu hình."
}

# ---- 6. Chạy playbook ----
run_playbook() {
  cd "$WORKDIR/ansible"
  info "Kiểm tra syntax..."
  ansible-playbook playbook.yml --syntax-check >/dev/null
  ok "Syntax OK"

  info "Test kết nối SSH tới 3 node..."
  if ! ansible all -m ping >/dev/null 2>&1; then
    warn "Ping fail — có thể do host key chưa biết. Đang ssh-keyscan..."
    for ip in "$MASTER_IP" "$WORKER1_IP" "$WORKER2_IP"; do
      ssh-keyscan -p "$SSH_PORT" -H "$ip" >> "$HOME/.ssh/known_hosts" 2>/dev/null || true
    done
    ansible all -m ping >/dev/null 2>&1 || die "Vẫn không SSH được. Kiểm tra ssh-copy-id tới 3 node."
  fi
  ok "SSH tới 3 node OK"

  echo
  info "Bắt đầu cài RKE2 (mất ~5-10 phút)..."
  ansible-playbook playbook.yml

  echo
  ok "Hoàn tất! Dùng kubeconfig:"
  echo "    export KUBECONFIG=$WORKDIR/ansible/kubeconfig"
  echo "    kubectl get nodes -o wide"
}

# ---- Main ----
main() {
  echo -e "${C_GREEN}"
  echo "╔═══════════════════════════════════════════╗"
  echo "║   Lab 6 - RKE2 Cluster Bootstrap          ║"
  echo "║   1 master + 2 workers                    ║"
  echo "╚═══════════════════════════════════════════╝"
  echo -e "${C_OFF}"
  install_ansible
  install_collections
  fetch_files
  wizard
  generate_config
  run_playbook
}

main "$@"
