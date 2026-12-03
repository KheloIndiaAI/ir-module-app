#!/usr/bin/env bash
# Server bootstrap. Runs ONCE on the instance as root (passed as EC2 user-data by 01-create-ec2.sh).
# Ubuntu 24.04. Installs Docker + compose plugin and prepares /opt/ir-module.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y docker.io docker-compose-v2 curl
systemctl enable --now docker
usermod -aG docker ubuntu
install -d -o ubuntu -g ubuntu /opt/ir-module /opt/ir-module/releases
echo "bootstrap done" > /var/log/ir-bootstrap.done
