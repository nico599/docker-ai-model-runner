#!/usr/bin/env bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Elevating to root with sudo..."
  exec sudo bash "$0" "$@"
fi

apt-get update
apt-get install -y --no-install-recommends \
  ca-certificates curl gnupg lsb-release apt-transport-https \
  git build-essential cmake python3 python3-pip wget unzip pkg-config gnupg \
  ca-certificates

mkdir -p /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/debian/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/debian $(lsb_release -cs) stable" > /etc/apt/sources.list.d/docker.list

apt-get update
apt-get install -y --no-install-recommends docker-ce docker-ce-cli containerd.io docker-compose-plugin

python3 -m pip install --upgrade pip
pip3 install --no-cache-dir huggingface-hub

# Add invoking user to docker group so they can run docker without sudo
if [ -n "${SUDO_USER:-}" ]; then
  user="$SUDO_USER"
else
  user="$(logname 2>/dev/null || true)"
fi
if [ -n "$user" ] && id "$user" &>/dev/null; then
  usermod -aG docker "$user" || true
  echo "Added $user to docker group. Re-login for group changes to take effect."
fi

systemctl enable --now docker || true

echo "Bootstrap complete. To build the image run from your project root:"
echo "  docker build -t pantheon-llama:latest docker/pantheon-llama"
